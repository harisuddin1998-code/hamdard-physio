-- ہم-Dard — business logic.
-- Rule: clients never write tables directly. Every mutation is an RPC below
-- (SECURITY DEFINER), which checks the caller's role and ownership, then calls helpers
-- in the private `internal` schema (not exposed through the API).
-- Errors are raised as short codes (e.g. 'LEAD_TAKEN'); the app maps them to Urdu/English messages.

create schema if not exists internal;
revoke all on schema internal from public;

-- ═════════════════════════ Pure helpers ═════════════════════════

-- Lead-fee slabs (from the offered per-session rate)
create or replace function internal.lead_fee_for(p_rate int)
returns int language sql immutable as $$
  select case when p_rate <= 1500 then 350
              when p_rate <= 2500 then 600
              else 1000 end
$$;

create or replace function internal.haversine_km(lat1 numeric, lng1 numeric, lat2 numeric, lng2 numeric)
returns numeric language sql immutable as $$
  select (6371 * 2 * asin(sqrt(
           power(sin(radians((lat2 - lat1) / 2)), 2) +
           cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians((lng2 - lng1) / 2)), 2)
         )))::numeric
$$;

create or replace function internal.owns_path(p_path text, p_uid uuid)
returns boolean language sql immutable as $$
  select p_path is not null and p_path like p_uid::text || '/%' and p_path not like '%..%'
$$;

-- ═════════════════════════ Auth helpers ═════════════════════════

create or replace function public.my_role()
returns public.user_role language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid() and is_active
$$;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'ADMIN' from profiles where id = auth.uid() and is_active), false)
$$;

create or replace function internal.require_role(p_role public.user_role)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if not exists (select 1 from profiles where id = uid and role = p_role and is_active) then
    raise exception 'FORBIDDEN';
  end if;
  return uid;
end $$;

-- Returns the caller's doctor profile; with p_approved, requires verification APPROVED.
create or replace function internal.require_doctor(p_approved boolean)
returns public.doctor_profiles language plpgsql stable security definer set search_path = public as $$
declare d doctor_profiles;
begin
  perform internal.require_role('DOCTOR');
  select * into d from doctor_profiles where user_id = auth.uid();
  if not found then raise exception 'DOCTOR_PROFILE_MISSING'; end if;
  if p_approved and d.verification_status <> 'APPROVED' then raise exception 'NOT_VERIFIED'; end if;
  return d;
end $$;

create or replace function internal.validate_areas(p_city_id int, p_area_ids int[])
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if p_area_ids is null or cardinality(p_area_ids) = 0 then raise exception 'AREAS_REQUIRED'; end if;
  if exists (select 1 from unnest(p_area_ids) x(id)
             where not exists (select 1 from areas a where a.id = x.id and a.city_id = p_city_id)) then
    raise exception 'INVALID_AREA';
  end if;
end $$;

-- Does doctor d cover post p (selected area OR within travel radius)?
create or replace function internal.doctor_covers(p_doctor uuid, p_post bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from patient_posts p
    join doctor_profiles d on d.user_id = p_doctor and d.city_id = p.city_id
    left join areas a on a.id = p.area_id
    where p.id = p_post
      and ( p.area_id in (select da.area_id from doctor_areas da where da.doctor_id = p_doctor)
            or internal.haversine_km(d.base_lat, d.base_lng, coalesce(p.lat, a.lat), coalesce(p.lng, a.lng))
               <= d.travel_radius_km )
  )
$$;

-- ═════════════════════════ Wallet ledger ═════════════════════════
-- The only code path that changes wallet balances. Locks the wallet row and writes a ledger entry.
create or replace function internal.wallet_post(
  p_doctor uuid, p_type public.wallet_txn_type, p_amount int,
  p_appt bigint default null, p_topup bigint default null,
  p_note text default null, p_direction smallint default 1)
returns void language plpgsql security definer set search_path = public as $$
declare w wallets;
begin
  if p_amount is null or p_amount <= 0 then return; end if;   -- zero-fee repeat sessions: nothing to post
  select * into w from wallets where doctor_id = p_doctor for update;
  if not found then raise exception 'WALLET_NOT_FOUND'; end if;

  case p_type
    when 'TOPUP' then
      w.available_balance := w.available_balance + p_amount;
    when 'HOLD' then
      if w.available_balance < p_amount then raise exception 'INSUFFICIENT_BALANCE'; end if;
      w.available_balance := w.available_balance - p_amount;
      w.held_balance      := w.held_balance + p_amount;
    when 'DEDUCT' then
      w.held_balance := w.held_balance - p_amount;
    when 'REFUND' then
      w.held_balance      := w.held_balance - p_amount;
      w.available_balance := w.available_balance + p_amount;
    when 'ADJUSTMENT' then
      w.available_balance := w.available_balance + p_direction * p_amount;
  end case;

  if w.available_balance < 0 or w.held_balance < 0 then raise exception 'WALLET_NEGATIVE'; end if;

  update wallets set available_balance = w.available_balance, held_balance = w.held_balance, updated_at = now()
   where id = w.id;

  insert into wallet_transactions (wallet_id, type, amount, direction, available_after, held_after,
                                   appointment_id, topup_request_id, created_by, note)
  values (w.id, p_type, p_amount, p_direction, w.available_balance, w.held_balance,
          p_appt, p_topup, auth.uid(), p_note);
end $$;

-- ═════════════════════════ Appointment state machine ═════════════════════════
create or replace function internal.transition(p_appt bigint, p_to public.appt_status, p_note text default null)
returns public.appointments language plpgsql security definer set search_path = public as $$
declare a appointments; old_status appt_status; ok boolean;
begin
  select * into a from appointments where id = p_appt for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  old_status := a.status;

  ok := case p_to
    when 'PENDING_CALL'   then old_status = 'ACCEPTED'
    when 'CALL_CONFIRMED' then old_status = 'PENDING_CALL'
    when 'ARRIVED'        then old_status = 'CALL_CONFIRMED'
    when 'COMPLETED'      then old_status in ('CALL_CONFIRMED','ARRIVED')
    when 'DISPUTED'       then old_status in ('ACCEPTED','PENDING_CALL','CALL_CONFIRMED','ARRIVED','COMPLETED')
    when 'SETTLED'        then old_status in ('CALL_CONFIRMED','ARRIVED','COMPLETED','DISPUTED','CANCELLED')
    when 'REFUNDED'       then old_status in ('ACCEPTED','PENDING_CALL','CALL_CONFIRMED','ARRIVED','COMPLETED','DISPUTED','CANCELLED')
    when 'CANCELLED'      then old_status in ('ACCEPTED','PENDING_CALL','CALL_CONFIRMED')
    else false
  end;
  if not ok then
    raise exception 'INVALID_TRANSITION' using detail = format('%s -> %s', old_status, p_to);
  end if;

  update appointments set
    status               = p_to,
    details_submitted_at = case when p_to = 'PENDING_CALL' then now() else details_submitted_at end,
    arrived_at           = case when p_to = 'ARRIVED'      then now() else arrived_at end,
    ended_at             = case when p_to = 'COMPLETED'    then now() else ended_at end,
    settled_at           = case when p_to in ('SETTLED','REFUNDED') then now() else settled_at end,
    cancelled_at         = case when p_to = 'CANCELLED'    then now() else cancelled_at end
  where id = p_appt
  returning * into a;

  insert into appointment_status_history (appointment_id, from_status, to_status, actor_id, note)
  values (p_appt, old_status, p_to, auth.uid(), p_note);
  return a;
end $$;

create or replace function internal.close_pending_alerts(p_appt bigint)
returns void language sql security definer set search_path = public as $$
  update patient_alerts set closed_at = now()
   where appointment_id = p_appt and response is null and closed_at is null
$$;

-- SETTLED: held fee becomes platform revenue; first settled lead session links doctor↔patient (future sessions free).
create or replace function internal.settle(p_appt bigint, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare a appointments;
begin
  a := internal.transition(p_appt, 'SETTLED', p_note);
  perform internal.wallet_post(a.doctor_id, 'DEDUCT', a.lead_fee, a.id, null, coalesce(p_note, 'Lead fee deducted'));
  if a.is_lead_session and a.cancelled_at is null then
    insert into doctor_patient_links (doctor_id, patient_id, first_appointment_id)
    values (a.doctor_id, a.patient_id, a.id) on conflict do nothing;
  end if;
  perform internal.close_pending_alerts(a.id);
  update disputes set resolution = 'SETTLE', resolved_by = auth.uid(), resolved_at = now(),
                      admin_notes = coalesce(admin_notes, p_note)
   where appointment_id = a.id and resolution is null;
end $$;

-- REFUNDED: held fee returns to available balance.
create or replace function internal.refund(p_appt bigint, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare a appointments;
begin
  a := internal.transition(p_appt, 'REFUNDED', p_note);
  perform internal.wallet_post(a.doctor_id, 'REFUND', a.lead_fee, a.id, null, coalesce(p_note, 'Lead fee refunded'));
  perform internal.close_pending_alerts(a.id);
  update disputes set resolution = 'REFUND', resolved_by = auth.uid(), resolved_at = now(),
                      admin_notes = coalesce(admin_notes, p_note)
   where appointment_id = a.id and resolution is null;
end $$;

-- One JSON shape for an appointment, used by all three portals (callers redact per role).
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
        'phone', coalesce(p.contact_phone, '+' || pp.phone)),
    'post', case when p.id is null then null else jsonb_build_object(
        'condition_text', p.condition_text, 'condition_tag', p.condition_tag,
        'preferred_slot', p.preferred_slot, 'preferred_date', p.preferred_date,
        'offered_rate', p.offered_rate, 'address_note', p.address_note,
        'city', c.name, 'area', ar.name,
        'lat', coalesce(p.lat, ar.lat), 'lng', coalesce(p.lng, ar.lng)) end,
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
  left join patient_posts p on p.id = a.post_id
  left join cities c on c.id = p.city_id
  left join areas ar on ar.id = p.area_id
  where a.id = p_appt
$$;

-- ═════════════════════════ Signup trigger ═════════════════════════
create or replace function internal.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- Everyone starts as PATIENT; register_doctor() promotes; ADMIN is only granted via SQL.
  insert into public.profiles (id, phone, email, full_name)
  values (new.id, nullif(new.phone, ''), new.email, new.raw_user_meta_data ->> 'full_name')
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function internal.handle_new_user();

-- ═════════════════════════ PATIENT RPCs ═════════════════════════

create or replace function public.create_post(
  p_patient_name text, p_city_id int, p_area_id int, p_lat numeric, p_lng numeric,
  p_address_note text, p_condition_text text, p_condition_tag text,
  p_preferred_slot text, p_preferred_date date, p_offered_rate int)
returns bigint language plpgsql security definer set search_path = public as $$
declare uid uuid; ph text; new_id bigint;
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

  insert into patient_posts (patient_id, patient_name, contact_phone, city_id, area_id, lat, lng, address_note,
                             condition_text, condition_tag, preferred_slot, preferred_date, offered_rate, lead_fee)
  values (uid, trim(p_patient_name), '+' || ph, p_city_id, p_area_id, p_lat, p_lng, p_address_note,
          trim(p_condition_text), p_condition_tag, p_preferred_slot, p_preferred_date, p_offered_rate,
          internal.lead_fee_for(p_offered_rate))
  returning id into new_id;

  update profiles set full_name = coalesce(full_name, trim(p_patient_name)) where id = uid;
  return new_id;
end $$;

create or replace function public.cancel_post(p_post_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  uid := internal.require_role('PATIENT');
  update patient_posts set status = 'CANCELLED'
   where id = p_post_id and patient_id = uid and status = 'POSTED';
  if not found then raise exception 'CANNOT_CANCEL'; end if;
end $$;

create or replace function public.patient_appointments()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare uid uuid;
begin
  uid := internal.require_role('PATIENT');
  return coalesce((
    select jsonb_agg(internal.appointment_card(a.id) - 'lead_fee' - 'open_flags' - 'is_lead_session'
                     order by a.created_at desc)
      from appointments a where a.patient_id = uid), '[]'::jsonb);
end $$;

-- Patient's 2-tap answers to "Has your physiotherapist arrived?" / "Was your session completed satisfactorily?"
create or replace function public.respond_alert(
  p_alert_id bigint, p_response public.alert_response,
  p_reason public.dispute_reason default null, p_description text default null)
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid; al patient_alerts; a appointments;
begin
  uid := internal.require_role('PATIENT');
  select * into al from patient_alerts where id = p_alert_id and patient_id = uid for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if al.response is not null or al.closed_at is not null then raise exception 'ALERT_ALREADY_ANSWERED'; end if;
  select * into a from appointments where id = al.appointment_id for update;

  if al.type = 'ARRIVAL_CHECK' then
    if p_response not in ('YES','NOT_YET') then raise exception 'INVALID_RESPONSE'; end if;
    update patient_alerts set response = p_response, responded_at = now() where id = al.id;
    if p_response = 'YES' then
      if a.status = 'CALL_CONFIRMED' then
        perform internal.transition(a.id, 'ARRIVED', 'Patient confirmed arrival');
      end if;
      update ops_flags set is_open = false, resolved_at = now(), resolution_note = 'Auto: patient confirmed arrival'
       where appointment_id = a.id and is_open and type in ('ARRIVAL_NOT_YET','ARRIVAL_NO_RESPONSE');
      return 'ARRIVED';
    else
      insert into ops_flags (appointment_id, type, details)
      values (a.id, 'ARRIVAL_NOT_YET', 'Patient says physiotherapist has not arrived yet')
      on conflict (appointment_id, type) where is_open do nothing;
      return 'FLAGGED';
    end if;

  else  -- COMPLETION_CHECK
    if p_response not in ('YES','REPORT_ISSUE') then raise exception 'INVALID_RESPONSE'; end if;
    if a.status <> 'COMPLETED' then raise exception 'INVALID_TRANSITION'; end if;
    update patient_alerts set response = p_response, responded_at = now() where id = al.id;
    if p_response = 'YES' then
      perform internal.settle(a.id, 'Patient confirmed session completed');
      return 'SETTLED';
    else
      perform internal.transition(a.id, 'DISPUTED', 'Patient reported an issue');
      insert into disputes (appointment_id, raised_by, reason, description)
      values (a.id, uid, coalesce(p_reason, 'OTHER'), p_description);
      return 'DISPUTED';
    end if;
  end if;
end $$;

-- ═════════════════════════ DOCTOR RPCs ═════════════════════════

create or replace function public.register_doctor(
  p_full_name text, p_cnic_number text, p_cnic_front_path text, p_cnic_back_path text,
  p_degree_title text, p_degree_doc_path text, p_license_number text, p_license_doc_path text,
  p_experience_years int, p_gender text, p_city_id int, p_area_ids int[], p_travel_radius_km int,
  p_base_lat numeric, p_base_lng numeric,
  p_payout_method public.payout_method, p_payout_account_no text, p_payout_account_title text)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r user_role; st verification_status;
begin
  if uid is null then raise exception 'NOT_AUTHENTICATED'; end if;
  select role into r from profiles where id = uid;
  if r = 'ADMIN' then raise exception 'FORBIDDEN'; end if;
  if r = 'PATIENT' and exists (select 1 from patient_posts where patient_id = uid) then
    raise exception 'PHONE_USED_BY_PATIENT';
  end if;
  select verification_status into st from doctor_profiles where user_id = uid;
  if st = 'APPROVED' then raise exception 'ALREADY_APPROVED'; end if;

  if not (internal.owns_path(p_cnic_front_path, uid) and internal.owns_path(p_cnic_back_path, uid)
          and internal.owns_path(p_degree_doc_path, uid)
          and (p_license_doc_path is null or internal.owns_path(p_license_doc_path, uid))) then
    raise exception 'INVALID_DOCUMENT_PATH';
  end if;
  perform internal.validate_areas(p_city_id, p_area_ids);

  update profiles set role = 'DOCTOR', full_name = trim(p_full_name) where id = uid;

  insert into doctor_profiles (user_id, full_name, cnic_number, cnic_front_path, cnic_back_path,
    degree_title, degree_doc_path, license_number, license_doc_path, experience_years, gender,
    city_id, base_lat, base_lng, travel_radius_km, payout_method, payout_account_no, payout_account_title)
  values (uid, trim(p_full_name), p_cnic_number, p_cnic_front_path, p_cnic_back_path,
    p_degree_title, p_degree_doc_path, p_license_number, p_license_doc_path, p_experience_years, p_gender,
    p_city_id, p_base_lat, p_base_lng, p_travel_radius_km, p_payout_method, p_payout_account_no, p_payout_account_title)
  on conflict (user_id) do update set
    full_name = excluded.full_name, cnic_number = excluded.cnic_number,
    cnic_front_path = excluded.cnic_front_path, cnic_back_path = excluded.cnic_back_path,
    degree_title = excluded.degree_title, degree_doc_path = excluded.degree_doc_path,
    license_number = excluded.license_number, license_doc_path = excluded.license_doc_path,
    experience_years = excluded.experience_years, gender = excluded.gender, city_id = excluded.city_id,
    base_lat = excluded.base_lat, base_lng = excluded.base_lng, travel_radius_km = excluded.travel_radius_km,
    payout_method = excluded.payout_method, payout_account_no = excluded.payout_account_no,
    payout_account_title = excluded.payout_account_title,
    verification_status = 'PENDING', rejection_reason = null, verified_by = null, verified_at = null;

  delete from doctor_areas where doctor_id = uid;
  insert into doctor_areas (doctor_id, area_id) select distinct uid, unnest(p_area_ids);
  insert into wallets (doctor_id) values (uid) on conflict (doctor_id) do nothing;
exception
  when unique_violation then raise exception 'CNIC_ALREADY_REGISTERED';
end $$;

create or replace function public.update_doctor_settings(
  p_city_id int, p_area_ids int[], p_travel_radius_km int,
  p_base_lat numeric, p_base_lng numeric, p_is_accepting_leads boolean)
returns void language plpgsql security definer set search_path = public as $$
declare d doctor_profiles;
begin
  d := internal.require_doctor(false);
  perform internal.validate_areas(p_city_id, p_area_ids);
  update doctor_profiles set city_id = p_city_id, travel_radius_km = p_travel_radius_km,
         base_lat = p_base_lat, base_lng = p_base_lng, is_accepting_leads = p_is_accepting_leads
   where user_id = d.user_id;
  delete from doctor_areas where doctor_id = d.user_id;
  insert into doctor_areas (doctor_id, area_id) select distinct d.user_id, unnest(p_area_ids);
end $$;

-- Leads feed: strictly city + (area OR radius) + affordable. No contact details before acceptance.
create or replace function public.get_lead_feed()
returns table (post_id bigint, patient_first_name text, area_name text, condition_text text,
               condition_tag text, preferred_slot text, preferred_date date, offered_rate int,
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
         p.condition_text, p.condition_tag, p.preferred_slot, p.preferred_date, p.offered_rate,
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

-- Accept a lead: atomic. First doctor wins; fee goes on HOLD in the same transaction.
create or replace function public.accept_lead(p_post_id bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; p patient_posts; linked boolean; fee int; sess int; appt_id bigint;
begin
  d := internal.require_doctor(true);
  if not d.is_accepting_leads then raise exception 'NOT_ACCEPTING_LEADS'; end if;

  update patient_posts set status = 'ACCEPTED', accepted_by = d.user_id, accepted_at = now()
   where id = p_post_id and status = 'POSTED' and expires_at > now()
   returning * into p;
  if not found then raise exception 'LEAD_TAKEN'; end if;

  if not internal.doctor_covers(d.user_id, p.id) then raise exception 'LEAD_NOT_IN_AREA'; end if;

  linked := exists (select 1 from doctor_patient_links where doctor_id = d.user_id and patient_id = p.patient_id);
  fee := case when linked then 0 else p.lead_fee end;
  select coalesce(max(session_number), 0) + 1 into sess
    from appointments where doctor_id = d.user_id and patient_id = p.patient_id and status = 'SETTLED';

  insert into appointments (post_id, patient_id, doctor_id, session_number, is_lead_session, lead_fee, agreed_rate)
  values (p.id, p.patient_id, d.user_id, sess, not linked, fee, p.offered_rate)
  returning id into appt_id;

  insert into appointment_status_history (appointment_id, from_status, to_status, actor_id, note)
  values (appt_id, null, 'ACCEPTED', d.user_id, format('Lead accepted, fee Rs. %s on hold', fee));

  perform internal.wallet_post(d.user_id, 'HOLD', fee, appt_id, null, format('Lead fee hold — post #%s', p.id));
  return appt_id;
end $$;

-- Appointment form (editable until ops confirms the call)
create or replace function public.submit_appointment_details(
  p_appointment_id bigint, p_scheduled_at timestamptz, p_agreed_rate int, p_notes text default null)
returns void language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; a appointments;
begin
  d := internal.require_doctor(true);
  select * into a from appointments where id = p_appointment_id and doctor_id = d.user_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if a.status not in ('ACCEPTED','PENDING_CALL') then raise exception 'INVALID_TRANSITION'; end if;
  if p_scheduled_at is null or p_scheduled_at < now() then raise exception 'INVALID_SCHEDULE'; end if;
  if p_agreed_rate is null or p_agreed_rate < 500 then raise exception 'RATE_TOO_LOW'; end if;

  update appointments set scheduled_at = p_scheduled_at, agreed_rate = p_agreed_rate, doctor_notes = p_notes
   where id = a.id;
  if a.status = 'ACCEPTED' then
    perform internal.transition(a.id, 'PENDING_CALL', 'Appointment details submitted');
  end if;
  update ops_flags set is_open = false, resolved_at = now(), resolution_note = 'Auto: details submitted'
   where appointment_id = a.id and is_open and type = 'STALE_ACCEPTANCE';
end $$;

-- "Session End": → COMPLETED and immediately ask the patient to confirm.
create or replace function public.end_session(p_appointment_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; a appointments;
begin
  d := internal.require_doctor(true);
  select * into a from appointments where id = p_appointment_id and doctor_id = d.user_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  if a.scheduled_at is not null and now() < a.scheduled_at - interval '30 minutes' then
    raise exception 'TOO_EARLY';
  end if;
  perform internal.transition(a.id, 'COMPLETED', 'Doctor ended session');
  perform internal.close_pending_alerts(a.id);
  insert into patient_alerts (appointment_id, patient_id, type) values (a.id, a.patient_id, 'COMPLETION_CHECK');
end $$;

-- Doctor cancels before the visit: lead returns to the feed; held fee waits for an admin decision.
create or replace function public.doctor_cancel_appointment(p_appointment_id bigint, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; a appointments;
begin
  d := internal.require_doctor(true);
  select * into a from appointments where id = p_appointment_id and doctor_id = d.user_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;

  perform internal.transition(a.id, 'CANCELLED', p_reason);
  update appointments set cancel_reason = p_reason where id = a.id;
  perform internal.close_pending_alerts(a.id);

  if a.post_id is not null then
    update patient_posts set status = 'POSTED', accepted_by = null, accepted_at = null,
           expires_at = greatest(expires_at, now() + interval '24 hours')
     where id = a.post_id and status = 'ACCEPTED';
  end if;
  if a.lead_fee > 0 then
    insert into ops_flags (appointment_id, type, details)
    values (a.id, 'DOCTOR_CANCELLED', format('Doctor cancelled: %s. Decide refund/settle of Rs. %s hold.', p_reason, a.lead_fee))
    on conflict (appointment_id, type) where is_open do nothing;
  end if;
end $$;

create or replace function public.report_fake_lead(p_appointment_id bigint, p_description text)
returns void language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; a appointments;
begin
  d := internal.require_doctor(true);
  select * into a from appointments where id = p_appointment_id and doctor_id = d.user_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  if a.status = 'COMPLETED' then raise exception 'INVALID_TRANSITION'; end if;  -- patient owns post-session disputes
  perform internal.transition(a.id, 'DISPUTED', 'Doctor reported fake lead / no-show');
  perform internal.close_pending_alerts(a.id);
  insert into disputes (appointment_id, raised_by, reason, description)
  values (a.id, d.user_id, 'FAKE_LEAD', p_description);
end $$;

-- Repeat session with an existing patient: Rs. 0 platform fee, no ops call needed.
create or replace function public.book_repeat_session(
  p_patient_id uuid, p_scheduled_at timestamptz, p_agreed_rate int, p_notes text default null)
returns bigint language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; sess int; appt_id bigint;
begin
  d := internal.require_doctor(true);
  if not exists (select 1 from doctor_patient_links where doctor_id = d.user_id and patient_id = p_patient_id) then
    raise exception 'NOT_YOUR_PATIENT';
  end if;
  if p_scheduled_at is null or p_scheduled_at < now() then raise exception 'INVALID_SCHEDULE'; end if;
  if p_agreed_rate is null or p_agreed_rate < 500 then raise exception 'RATE_TOO_LOW'; end if;

  select coalesce(max(session_number), 0) + 1 into sess
    from appointments where doctor_id = d.user_id and patient_id = p_patient_id and status = 'SETTLED';

  insert into appointments (patient_id, doctor_id, session_number, is_lead_session, lead_fee,
                            scheduled_at, agreed_rate, doctor_notes, status, details_submitted_at)
  values (p_patient_id, d.user_id, sess, false, 0, p_scheduled_at, p_agreed_rate, p_notes, 'CALL_CONFIRMED', now())
  returning id into appt_id;

  insert into appointment_status_history (appointment_id, from_status, to_status, actor_id, note)
  values (appt_id, null, 'CALL_CONFIRMED', d.user_id, format('Repeat session #%s booked (no platform fee)', sess));
  return appt_id;
end $$;

create or replace function public.request_topup(
  p_amount int, p_method public.payout_method, p_sender_account text,
  p_txn_reference text, p_screenshot_path text)
returns bigint language plpgsql security definer set search_path = public as $$
declare d doctor_profiles; new_id bigint;
begin
  d := internal.require_doctor(false);
  if not internal.owns_path(p_screenshot_path, d.user_id) then raise exception 'INVALID_DOCUMENT_PATH'; end if;
  if coalesce(trim(p_txn_reference), '') = '' then raise exception 'TXN_REFERENCE_REQUIRED'; end if;
  insert into topup_requests (doctor_id, amount, method, sender_account, txn_reference, screenshot_path)
  values (d.user_id, p_amount, p_method, p_sender_account, upper(trim(p_txn_reference)), p_screenshot_path)
  returning id into new_id;
  return new_id;
exception
  when unique_violation then raise exception 'DUPLICATE_TXN_REFERENCE';
  when check_violation  then raise exception 'INVALID_AMOUNT';
end $$;

create or replace function public.doctor_appointments()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d doctor_profiles;
begin
  d := internal.require_doctor(false);
  return coalesce((
    select jsonb_agg(internal.appointment_card(a.id) - 'open_flags' order by a.created_at desc)
      from appointments a where a.doctor_id = d.user_id), '[]'::jsonb);
end $$;

create or replace function public.doctor_linked_patients()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d doctor_profiles;
begin
  d := internal.require_doctor(true);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'patient_id', l.patient_id,
             'name', coalesce(pp.full_name, 'Patient'),
             'phone', '+' || pp.phone,
             'linked_since', l.created_at,
             'sessions_done', (select count(*) from appointments x
                                where x.doctor_id = l.doctor_id and x.patient_id = l.patient_id and x.status = 'SETTLED'))
           order by l.created_at desc)
      from doctor_patient_links l join profiles pp on pp.id = l.patient_id
     where l.doctor_id = d.user_id), '[]'::jsonb);
end $$;

-- ═════════════════════════ ADMIN RPCs ═════════════════════════

create or replace function public.admin_review_doctor(p_doctor_id uuid, p_approve boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  uid := internal.require_role('ADMIN');
  if not p_approve and coalesce(trim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  update doctor_profiles set
    verification_status = case when p_approve then 'APPROVED'::verification_status else 'REJECTED' end,
    rejection_reason    = case when p_approve then null else p_reason end,
    verified_by = uid, verified_at = now()
  where user_id = p_doctor_id and verification_status = 'PENDING';
  if not found then raise exception 'NOT_PENDING'; end if;
  insert into wallets (doctor_id) values (p_doctor_id) on conflict (doctor_id) do nothing;
end $$;

create or replace function public.admin_review_topup(p_topup_id bigint, p_approve boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid; t topup_requests;
begin
  uid := internal.require_role('ADMIN');
  select * into t from topup_requests where id = p_topup_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if t.status <> 'PENDING' then raise exception 'NOT_PENDING'; end if;
  if not p_approve and coalesce(trim(p_reason), '') = '' then raise exception 'REASON_REQUIRED'; end if;

  update topup_requests set status = case when p_approve then 'APPROVED'::request_status else 'REJECTED' end,
         reviewed_by = uid, reviewed_at = now(), reject_reason = case when p_approve then null else p_reason end
   where id = t.id;
  if p_approve then
    perform internal.wallet_post(t.doctor_id, 'TOPUP', t.amount, null, t.id,
                                 format('%s top-up, ref %s', t.method, t.txn_reference));
  end if;
end $$;

create or replace function public.admin_confirm_call(
  p_appointment_id bigint, p_scheduled_at timestamptz default null,
  p_agreed_rate int default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  uid := internal.require_role('ADMIN');
  perform internal.transition(p_appointment_id, 'CALL_CONFIRMED', coalesce(p_note, 'Ops call confirmed with patient'));
  update appointments set call_confirmed_by = uid, call_confirmed_at = now(),
         scheduled_at = coalesce(p_scheduled_at, scheduled_at),
         agreed_rate  = coalesce(p_agreed_rate, agreed_rate)
   where id = p_appointment_id;
end $$;

create or replace function public.admin_settle_appointment(p_appointment_id bigint, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  perform internal.settle(p_appointment_id, coalesce(p_note, 'Manually settled by admin'));
end $$;

create or replace function public.admin_refund_appointment(p_appointment_id bigint, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  if coalesce(trim(p_note), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  perform internal.refund(p_appointment_id, p_note);
end $$;

create or replace function public.admin_resolve_dispute(
  p_dispute_id bigint, p_resolution public.dispute_resolution, p_notes text)
returns void language plpgsql security definer set search_path = public as $$
declare ds disputes;
begin
  perform internal.require_role('ADMIN');
  select * into ds from disputes where id = p_dispute_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if ds.resolution is not null then raise exception 'ALREADY_RESOLVED'; end if;
  update disputes set admin_notes = p_notes where id = ds.id;
  if p_resolution = 'SETTLE' then
    perform internal.settle(ds.appointment_id, coalesce(p_notes, 'Dispute resolved: settle'));
  else
    perform internal.refund(ds.appointment_id, coalesce(p_notes, 'Dispute resolved: refund'));
  end if;
end $$;

create or replace function public.admin_resolve_flag(p_flag_id bigint, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare uid uuid;
begin
  uid := internal.require_role('ADMIN');
  update ops_flags set is_open = false, resolved_by = uid, resolved_at = now(), resolution_note = p_note
   where id = p_flag_id and is_open;
  if not found then raise exception 'NOT_FOUND'; end if;
end $$;

create or replace function public.admin_adjust_wallet(p_doctor_id uuid, p_amount int, p_direction smallint, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  if coalesce(trim(p_note), '') = '' then raise exception 'REASON_REQUIRED'; end if;
  if p_direction not in (-1, 1) then raise exception 'INVALID_DIRECTION'; end if;
  perform internal.wallet_post(p_doctor_id, 'ADJUSTMENT', p_amount, null, null, p_note, p_direction);
end $$;

-- ── Admin read models ──
create or replace function public.admin_doctor_queue(p_status public.verification_status default 'PENDING')
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', d.user_id, 'full_name', d.full_name, 'phone', '+' || pr.phone,
      'cnic_number', d.cnic_number, 'cnic_front_path', d.cnic_front_path, 'cnic_back_path', d.cnic_back_path,
      'degree_title', d.degree_title, 'degree_doc_path', d.degree_doc_path,
      'license_number', d.license_number, 'license_doc_path', d.license_doc_path,
      'experience_years', d.experience_years, 'gender', d.gender,
      'city', c.name, 'travel_radius_km', d.travel_radius_km,
      'areas', (select jsonb_agg(a.name order by a.name) from doctor_areas da join areas a on a.id = da.area_id
                 where da.doctor_id = d.user_id),
      'payout_method', d.payout_method, 'payout_account_no', d.payout_account_no,
      'payout_account_title', d.payout_account_title,
      'verification_status', d.verification_status, 'rejection_reason', d.rejection_reason,
      'created_at', d.created_at) order by d.created_at)
    from doctor_profiles d join profiles pr on pr.id = d.user_id join cities c on c.id = d.city_id
    where d.verification_status = p_status), '[]'::jsonb);
end $$;

create or replace function public.admin_topup_queue(p_status public.request_status default 'PENDING')
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'doctor_id', t.doctor_id, 'doctor_name', d.full_name, 'doctor_phone', '+' || pr.phone,
      'amount', t.amount, 'method', t.method, 'sender_account', t.sender_account,
      'txn_reference', t.txn_reference, 'screenshot_path', t.screenshot_path,
      'status', t.status, 'reject_reason', t.reject_reason, 'created_at', t.created_at,
      'wallet_available', w.available_balance, 'wallet_held', w.held_balance) order by t.created_at)
    from topup_requests t
    join doctor_profiles d on d.user_id = t.doctor_id
    join profiles pr on pr.id = t.doctor_id
    left join wallets w on w.doctor_id = t.doctor_id
    where t.status = p_status), '[]'::jsonb);
end $$;

-- Appointments by status (call queue = ['PENDING_CALL']; live monitor = active statuses)
create or replace function public.admin_appointments(p_statuses public.appt_status[])
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  return coalesce((
    select jsonb_agg(internal.appointment_card(a.id) order by coalesce(a.scheduled_at, a.created_at))
      from appointments a where a.status = any (p_statuses)), '[]'::jsonb);
end $$;

create or replace function public.admin_flagged_appointments()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform internal.require_role('ADMIN');
  return coalesce((
    select jsonb_agg(internal.appointment_card(x.appointment_id) order by x.first_flag)
      from (select appointment_id, min(created_at) first_flag from ops_flags where is_open group by appointment_id) x
  ), '[]'::jsonb);
end $$;

create or replace function public.admin_stats()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare day_start timestamptz := date_trunc('day', now() at time zone 'Asia/Karachi') at time zone 'Asia/Karachi';
begin
  perform internal.require_role('ADMIN');
  return jsonb_build_object(
    'pending_doctors', (select count(*) from doctor_profiles where verification_status = 'PENDING'),
    'pending_topups',  (select count(*) from topup_requests where status = 'PENDING'),
    'call_queue',      (select count(*) from appointments where status = 'PENDING_CALL'),
    'open_disputes',   (select count(*) from disputes where resolution is null),
    'open_flags',      (select count(*) from ops_flags where is_open),
    'live_sessions',   (select count(*) from appointments where status in ('CALL_CONFIRMED','ARRIVED','COMPLETED')),
    'posts_today',     (select count(*) from patient_posts where created_at >= day_start),
    'settled_today',   (select count(*) from appointments where status = 'SETTLED' and settled_at >= day_start),
    'revenue_today',   (select coalesce(sum(amount), 0) from wallet_transactions where type = 'DEDUCT' and created_at >= day_start),
    'revenue_total',   (select coalesce(sum(amount), 0) from wallet_transactions where type = 'DEDUCT'),
    'held_total',      (select coalesce(sum(held_balance), 0) from wallets)
  );
end $$;

-- ═════════════════════════ Scheduled jobs (pg_cron, every 5 min) ═════════════════════════
create or replace function internal.run_scheduled_jobs()
returns jsonb language plpgsql security definer set search_path = public as $$
declare n_expired int; n_arrival int; n_reask int; n_noresp int; n_stale int; n_auto int := 0; r record;
begin
  -- 1. Expire stale posts
  update patient_posts set status = 'EXPIRED' where status = 'POSTED' and expires_at <= now();
  get diagnostics n_expired = row_count;

  -- 2. "Has your physiotherapist arrived?" at the scheduled time
  insert into patient_alerts (appointment_id, patient_id, type)
  select a.id, a.patient_id, 'ARRIVAL_CHECK' from appointments a
   where a.status = 'CALL_CONFIRMED' and a.scheduled_at <= now()
     and not exists (select 1 from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK');
  get diagnostics n_arrival = row_count;

  -- 3. Re-ask 15 min after "Not yet" (max 4 checks per appointment)
  insert into patient_alerts (appointment_id, patient_id, type)
  select a.id, a.patient_id, 'ARRIVAL_CHECK' from appointments a
   where a.status = 'CALL_CONFIRMED'
     and not exists (select 1 from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK'
                        and x.response is null and x.closed_at is null)
     and (select x.response from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK'
           order by x.sent_at desc limit 1) = 'NOT_YET'
     and (select max(x.responded_at) from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK')
           <= now() - interval '15 minutes'
     and (select count(*) from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK') < 4;
  get diagnostics n_reask = row_count;

  -- 4. No answer to arrival check within 30 min → ops flag (once per appointment)
  insert into ops_flags (appointment_id, type, details)
  select distinct x.appointment_id, 'ARRIVAL_NO_RESPONSE'::flag_type, 'Patient has not answered the arrival check for 30+ min'
    from patient_alerts x join appointments a on a.id = x.appointment_id
   where x.type = 'ARRIVAL_CHECK' and x.response is null and x.closed_at is null
     and x.sent_at <= now() - interval '30 minutes' and a.status = 'CALL_CONFIRMED'
     and not exists (select 1 from ops_flags f where f.appointment_id = x.appointment_id and f.type = 'ARRIVAL_NO_RESPONSE');
  get diagnostics n_noresp = row_count;

  -- 5. Session ended but patient silent for 24 h → auto-settle + flag for review
  for r in select id from appointments where status = 'COMPLETED' and ended_at <= now() - interval '24 hours' loop
    perform internal.settle(r.id, 'Auto-settled: no patient response within 24h');
    insert into ops_flags (appointment_id, type, details)
    values (r.id, 'COMPLETION_NO_RESPONSE', 'Auto-settled after 24h without patient confirmation')
    on conflict (appointment_id, type) where is_open do nothing;
    n_auto := n_auto + 1;
  end loop;

  -- 6. Lead accepted but appointment form not submitted within 2 h
  insert into ops_flags (appointment_id, type, details)
  select a.id, 'STALE_ACCEPTANCE', 'Appointment form not submitted within 2 hours of accepting'
    from appointments a
   where a.status = 'ACCEPTED' and a.created_at <= now() - interval '2 hours'
     and not exists (select 1 from ops_flags f where f.appointment_id = a.id and f.type = 'STALE_ACCEPTANCE');
  get diagnostics n_stale = row_count;

  return jsonb_build_object('expired_posts', n_expired, 'arrival_alerts', n_arrival, 'arrival_reasks', n_reask,
                            'no_response_flags', n_noresp, 'auto_settled', n_auto, 'stale_flags', n_stale);
end $$;

-- Internal helpers must never be callable through the API.
revoke all on all functions in schema internal from public, anon, authenticated;
