-- ہم-Dard — patient safety details: gender, CNIC (number + photo), mandatory home address, optional medical history.
-- Idempotent: safe to run on every start (existing databases pick it up; fresh ones run it after the base migrations).

-- ───────────── Columns & identity table ─────────────
alter table public.patient_posts add column if not exists patient_gender text check (patient_gender in ('MALE','FEMALE','OTHER'));
alter table public.patient_posts add column if not exists medical_history text check (length(medical_history) <= 1000);

-- One identity per patient, reused for every request. Readable only by the patient and ops (never by doctors).
create table if not exists public.patient_identity (
  user_id         uuid primary key references public.profiles(id) on delete cascade,
  gender          text not null check (gender in ('MALE','FEMALE','OTHER')),
  cnic_number     text not null check (cnic_number ~ '^[0-9]{13}$'),
  cnic_front_path text not null,                -- storage path in bucket patient-ids
  updated_at      timestamptz not null default now()
);
alter table public.patient_identity enable row level security;
revoke insert, update, delete, truncate on public.patient_identity from anon, authenticated;
drop policy if exists "own identity or admin" on public.patient_identity;
create policy "own identity or admin" on public.patient_identity for select to authenticated
  using (user_id = auth.uid() or public.is_admin());

-- ───────────── Private bucket for the CNIC photo ─────────────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('patient-ids', 'patient-ids', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
drop policy if exists "upload own patient ids" on storage.objects;
create policy "upload own patient ids" on storage.objects for insert to authenticated
  with check (bucket_id = 'patient-ids' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "read own patient ids or admin" on storage.objects;
create policy "read own patient ids or admin" on storage.objects for select to authenticated
  using (bucket_id = 'patient-ids' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- ───────────── Patient RPCs ─────────────
-- What the patient already has on file (so the form does not ask twice). Never returns the full CNIC.
create or replace function public.my_identity()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare uid uuid; r jsonb;
begin
  uid := internal.require_role('PATIENT');
  select jsonb_build_object('gender', gender, 'cnic_last4', right(cnic_number, 4)) into r
    from patient_identity where user_id = uid;
  return r;
end $$;

drop function if exists public.create_post(text,int,int,numeric,numeric,text,text,text,text,date,int);
create or replace function public.create_post(
  p_patient_name text, p_city_id int, p_area_id int, p_lat numeric, p_lng numeric,
  p_address_note text, p_condition_text text, p_condition_tag text,
  p_preferred_slot text, p_preferred_date date, p_offered_rate int,
  p_gender text default null, p_cnic_number text default null, p_cnic_path text default null,
  p_medical_history text default null)
returns bigint language plpgsql security definer set search_path = public as $$
declare uid uuid; ph text; new_id bigint; ident patient_identity;
        g text; n text; path text; med text;
begin
  uid := internal.require_role('PATIENT');
  select phone into ph from profiles where id = uid;
  if ph is null then raise exception 'PHONE_NOT_VERIFIED'; end if;
  if (select count(*) from patient_posts where patient_id = uid and status = 'POSTED') >= 3 then
    raise exception 'TOO_MANY_OPEN_POSTS';
  end if;
  if p_area_id is not null and not exists (select 1 from areas where id = p_area_id and city_id = p_city_id) then
    raise exception 'INVALID_AREA';
  end if;
  if p_offered_rate is null or p_offered_rate < 500 then raise exception 'RATE_TOO_LOW'; end if;
  if length(trim(coalesce(p_address_note, ''))) < 8 then raise exception 'ADDRESS_REQUIRED'; end if;

  -- Identity: use what is sent, else what is already on file.
  select * into ident from patient_identity where user_id = uid;
  g := coalesce(p_gender, ident.gender);
  n := coalesce(nullif(regexp_replace(coalesce(p_cnic_number, ''), '[^0-9]', '', 'g'), ''), ident.cnic_number);
  path := coalesce(p_cnic_path, ident.cnic_front_path);
  if g is null or g not in ('MALE','FEMALE','OTHER') then raise exception 'GENDER_REQUIRED'; end if;
  if n is null or n !~ '^[0-9]{13}$' then raise exception 'CNIC_INVALID'; end if;
  if path is null then raise exception 'CNIC_PHOTO_REQUIRED'; end if;
  if p_cnic_path is not null and split_part(p_cnic_path, '/', 1) <> uid::text then raise exception 'INVALID_FILE'; end if;

  med := nullif(trim(coalesce(p_medical_history, '')), '');
  if med is not null and length(med) > 1000 then raise exception 'MEDICAL_TOO_LONG'; end if;

  insert into patient_identity (user_id, gender, cnic_number, cnic_front_path)
  values (uid, g, n, path)
  on conflict (user_id) do update
    set gender = excluded.gender, cnic_number = excluded.cnic_number,
        cnic_front_path = excluded.cnic_front_path, updated_at = now();

  insert into patient_posts (patient_id, patient_name, contact_phone, city_id, area_id, lat, lng, address_note,
                             condition_text, condition_tag, preferred_slot, preferred_date, offered_rate, lead_fee,
                             patient_gender, medical_history)
  values (uid, trim(p_patient_name), '+' || ph, p_city_id, p_area_id, p_lat, p_lng, trim(p_address_note),
          trim(p_condition_text), p_condition_tag, p_preferred_slot, p_preferred_date, p_offered_rate,
          internal.lead_fee_for(p_offered_rate), g, med)
  returning id into new_id;

  update profiles set full_name = coalesce(full_name, trim(p_patient_name)) where id = uid;
  return new_id;
end $$;

-- ───────────── What doctors and ops see ─────────────
-- Doctors: gender + medical history appear in the lead feed (no phone, address or CNIC).
drop function if exists public.get_lead_feed();
create or replace function public.get_lead_feed()
returns table (post_id bigint, patient_first_name text, area_name text, condition_text text,
               condition_tag text, patient_gender text, medical_history text, preferred_slot text, preferred_date date, offered_rate int,
               lead_fee int, distance_km numeric, posted_at timestamptz, expires_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d doctor_profiles; bal int;
begin
  d := internal.require_doctor(true);
  if not d.is_accepting_leads then return; end if;
  select available_balance into bal from wallets where doctor_id = d.user_id;

  return query
  select p.id,
         split_part(p.patient_name, ' ', 1),
         a.name,
         p.condition_text, p.condition_tag, p.patient_gender, p.medical_history, p.preferred_slot, p.preferred_date, p.offered_rate,
         (case when l.doctor_id is not null then 0 else p.lead_fee end)::int,
         round(internal.haversine_km(d.base_lat, d.base_lng, coalesce(p.lat, a.lat), coalesce(p.lng, a.lng)), 1),
         p.created_at, p.expires_at
    from patient_posts p
    left join areas a on a.id = p.area_id
    left join doctor_patient_links l on l.doctor_id = d.user_id and l.patient_id = p.patient_id
   where p.status = 'POSTED' and p.expires_at > now()
     and p.city_id = d.city_id
     and internal.doctor_covers(d.user_id, p.id)
     and (case when l.doctor_id is not null then 0 else p.lead_fee end) <= coalesce(bal, 0)
   order by p.created_at desc;
end $$;

-- Appointment card: + patient gender, + medical history; CNIC details only when the caller is ops.
create or replace function internal.appointment_card(p_appt bigint)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', a.id, 'status', a.status, 'post_id', a.post_id,
    'session_number', a.session_number, 'is_lead_session', a.is_lead_session, 'lead_fee', a.lead_fee,
    'scheduled_at', a.scheduled_at, 'agreed_rate', a.agreed_rate, 'doctor_notes', a.doctor_notes,
    'created_at', a.created_at, 'details_submitted_at', a.details_submitted_at,
    'call_confirmed_at', a.call_confirmed_at, 'arrived_at', a.arrived_at, 'ended_at', a.ended_at,
    'settled_at', a.settled_at, 'cancelled_at', a.cancelled_at, 'cancel_reason', a.cancel_reason,
    'patient', jsonb_build_object(
        'id', a.patient_id,
        'name', coalesce(p.patient_name, pp.full_name),
        'phone', coalesce(p.contact_phone, '+' || pp.phone),
        'gender', coalesce(p.patient_gender, ident.gender)),
    'post', case when p.id is null then null else jsonb_build_object(
        'condition_text', p.condition_text, 'condition_tag', p.condition_tag,
        'preferred_slot', p.preferred_slot, 'preferred_date', p.preferred_date,
        'offered_rate', p.offered_rate, 'address_note', p.address_note, 'medical_history', p.medical_history,
        'city', c.name, 'area', ar.name,
        'lat', coalesce(p.lat, ar.lat), 'lng', coalesce(p.lng, ar.lng)) end,
    -- CNIC details: ops only (never shown to the doctor or in the patient's own list)
    'identity', case when public.is_admin() and ident.user_id is not null then jsonb_build_object(
        'gender', ident.gender, 'cnic_number', ident.cnic_number, 'cnic_front_path', ident.cnic_front_path) end,
    'doctor', jsonb_build_object(
        'id', a.doctor_id, 'name', d.full_name, 'phone', '+' || dp.phone,
        'degree', d.degree_title, 'experience_years', d.experience_years, 'gender', d.gender),
    'pending_alert', (select jsonb_build_object('id', al.id, 'type', al.type, 'sent_at', al.sent_at)
                        from patient_alerts al
                       where al.appointment_id = a.id and al.response is null and al.closed_at is null
                       order by al.sent_at desc limit 1),
    'open_flags', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'type', f.type, 'details', f.details,
                                                                'created_at', f.created_at) order by f.created_at)
                              from ops_flags f where f.appointment_id = a.id and f.is_open), '[]'::jsonb),
    'dispute', (select jsonb_build_object('id', ds.id, 'reason', ds.reason, 'description', ds.description,
                                          'resolution', ds.resolution, 'raised_by_doctor', ds.raised_by = a.doctor_id,
                                          'created_at', ds.created_at)
                  from disputes ds where ds.appointment_id = a.id)
  )
  from appointments a
  join doctor_profiles d on d.user_id = a.doctor_id
  join profiles dp on dp.id = a.doctor_id
  join profiles pp on pp.id = a.patient_id
  left join patient_identity ident on ident.user_id = a.patient_id
  left join patient_posts p on p.id = a.post_id
  left join cities c on c.id = p.city_id
  left join areas ar on ar.id = p.area_id
  where a.id = p_appt
$$;

