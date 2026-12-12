-- Hum-Dard Phase 0 security and reliability controls.
-- This migration is additive and intentionally keeps the appointment and wallet state machine intact.

-- ─────────────────────────────────────────────────────────────────────────────
-- Scoped administration and audit events
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.admin_permissions (
  admin_id uuid not null references public.profiles(id) on delete cascade,
  permission text not null check (permission in (
    'VERIFICATION_REVIEW', 'FINANCE_REVIEW', 'OPERATIONS_REVIEW',
    'SAFETY_REVIEW', 'PRIVACY_REVIEW', 'BACKUP_MANAGE', 'ADMIN_MANAGE'
  )),
  granted_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  primary key (admin_id, permission)
);
alter table public.admin_permissions enable row level security;
revoke all on public.admin_permissions from anon, authenticated;

create table if not exists public.admin_audit_events (
  id bigserial primary key,
  actor_id uuid not null references public.profiles(id),
  action text not null check (length(trim(action)) between 2 and 120),
  target_type text,
  target_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists admin_audit_events_actor_created_idx on public.admin_audit_events (actor_id, created_at desc);
create index if not exists admin_audit_events_target_idx on public.admin_audit_events (target_type, target_id, created_at desc);
alter table public.admin_audit_events enable row level security;
revoke all on public.admin_audit_events from anon, authenticated;

-- Existing administrators retain their current operational access until permissions are deliberately narrowed.
insert into public.admin_permissions (admin_id, permission, granted_by)
select p.id, x.permission, p.id
from public.profiles p
cross join (values
  ('VERIFICATION_REVIEW'), ('FINANCE_REVIEW'), ('OPERATIONS_REVIEW'),
  ('SAFETY_REVIEW'), ('PRIVACY_REVIEW'), ('BACKUP_MANAGE'), ('ADMIN_MANAGE')) x(permission)
where p.role = 'ADMIN' and p.is_active
on conflict do nothing;

create or replace function internal.has_admin_permission(p_permission text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_admin()
     and (
       not exists (select 1 from public.admin_permissions ap where ap.admin_id = auth.uid())
       or exists (select 1 from public.admin_permissions ap
                  where ap.admin_id = auth.uid() and ap.permission = p_permission)
     )
$$;

create or replace function public.audit_admin_action(
  p_action text, p_target_type text default null, p_target_id text default null, p_metadata jsonb default '{}'::jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); event_id bigint;
begin
  if not public.is_admin() then raise exception 'FORBIDDEN'; end if;
  insert into public.admin_audit_events(actor_id, action, target_type, target_id, metadata)
  values (uid, trim(p_action), p_target_type, p_target_id, coalesce(p_metadata, '{}'::jsonb))
  returning id into event_id;
  return event_id;
end $$;

create or replace function public.admin_grant_permission(p_admin_id uuid, p_permission text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not internal.has_admin_permission('ADMIN_MANAGE') then raise exception 'FORBIDDEN'; end if;
  if not exists (select 1 from profiles where id = p_admin_id and role = 'ADMIN' and is_active) then raise exception 'ADMIN_NOT_FOUND'; end if;
  insert into admin_permissions(admin_id, permission, granted_by) values (p_admin_id, p_permission, auth.uid()) on conflict do nothing;
  insert into admin_audit_events(actor_id, action, target_type, target_id, metadata)
  values (auth.uid(), 'GRANT_ADMIN_PERMISSION', 'PROFILE', p_admin_id::text, jsonb_build_object('permission', p_permission));
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- Account deletion requests and retention exceptions
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.account_deletion_requests (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'PENDING' check (status in ('PENDING', 'VERIFIED', 'APPROVED', 'REJECTED', 'COMPLETED')),
  reason text,
  requested_at timestamptz not null default now(),
  verified_at timestamptz,
  processed_by uuid references public.profiles(id),
  processed_at timestamptz,
  decision_note text,
  retention_reason text
);
create unique index if not exists account_deletion_one_open_idx on public.account_deletion_requests(user_id)
  where status in ('PENDING', 'VERIFIED', 'APPROVED');
create index if not exists account_deletion_queue_idx on public.account_deletion_requests(status, requested_at);
alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from anon, authenticated;

create table if not exists public.deletion_storage_cleanup (
  id bigserial primary key,
  request_id bigint not null references public.account_deletion_requests(id) on delete cascade,
  bucket_id text not null,
  object_path text not null,
  status text not null default 'PENDING' check (status in ('PENDING', 'DELETED', 'RETAINED', 'FAILED')),
  retention_reason text,
  processed_at timestamptz,
  unique(request_id, bucket_id, object_path)
);
alter table public.deletion_storage_cleanup enable row level security;
revoke all on public.deletion_storage_cleanup from anon, authenticated;

create or replace function public.request_account_deletion(p_reason text default null)
returns bigint language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); request_id bigint;
begin
  if uid is null then raise exception 'NOT_AUTHENTICATED'; end if;
  insert into account_deletion_requests(user_id, reason)
  values (uid, nullif(trim(p_reason), ''))
  returning id into request_id;
  insert into admin_audit_events(actor_id, action, target_type, target_id, metadata)
  values (uid, 'ACCOUNT_DELETION_REQUESTED', 'PROFILE', uid::text, jsonb_build_object('request_id', request_id));
  return request_id;
exception when unique_violation then
  select id into request_id from account_deletion_requests
   where user_id = uid and status in ('PENDING', 'VERIFIED', 'APPROVED') order by requested_at desc limit 1;
  return request_id;
end $$;

create or replace function public.admin_deletion_queue()
returns setof jsonb language sql security definer set search_path = public as $$
  select jsonb_build_object(
    'id', r.id, 'user_id', r.user_id, 'status', r.status, 'reason', r.reason,
    'requested_at', r.requested_at, 'phone', p.phone, 'name', p.full_name,
    'open_appointments', (select count(*) from appointments a where a.patient_id = r.user_id and a.status in ('ACCEPTED','PENDING_CALL','CALL_CONFIRMED','ARRIVED','COMPLETED','DISPUTED'))
  )
  from account_deletion_requests r join profiles p on p.id = r.user_id
  where internal.has_admin_permission('PRIVACY_REVIEW') and r.status in ('PENDING','VERIFIED','APPROVED')
  order by r.requested_at
$$;

create or replace function public.admin_process_deletion(
  p_request_id bigint, p_decision text, p_note text, p_retention_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare r account_deletion_requests; uid uuid; p record;
begin
  if not internal.has_admin_permission('PRIVACY_REVIEW') then raise exception 'FORBIDDEN'; end if;
  select * into r from account_deletion_requests where id = p_request_id for update;
  if not found then raise exception 'DELETION_REQUEST_NOT_FOUND'; end if;
  if p_decision not in ('APPROVED','REJECTED') then raise exception 'INVALID_DECISION'; end if;
  uid := r.user_id;
  update account_deletion_requests set status = p_decision, processed_by = auth.uid(), processed_at = now(),
    decision_note = nullif(trim(p_note), ''), retention_reason = nullif(trim(p_retention_reason), '')
    where id = p_request_id;
  if p_decision = 'APPROVED' then
    insert into deletion_storage_cleanup(request_id, bucket_id, object_path)
      select p_request_id, o.bucket_id, o.name from storage.objects o where split_part(o.name, '/', 1) = uid::text
      on conflict do nothing;
    -- Keep financial/status history for the documented retention exception, while removing identity content.
    update profiles set full_name = null, phone = null, email = null where id = uid;
    update patient_posts set patient_name = 'Deleted patient', contact_phone = '[deleted]', address_note = null, medical_history = null where patient_id = uid;
    insert into admin_audit_events(actor_id, action, target_type, target_id, metadata)
      values (auth.uid(), 'ACCOUNT_DELETION_APPROVED', 'PROFILE', uid::text, jsonb_build_object('request_id', p_request_id, 'retention_reason', p_retention_reason));
  else
    insert into admin_audit_events(actor_id, action, target_type, target_id, metadata)
      values (auth.uid(), 'ACCOUNT_DELETION_REJECTED', 'PROFILE', uid::text, jsonb_build_object('request_id', p_request_id));
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- Push delivery interface and acknowledgement tracking
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.push_devices (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  provider text not null check (provider in ('FCM','APNS','WEBPUSH')),
  token text not null,
  platform text not null,
  is_active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique(provider, token)
);
alter table public.push_devices enable row level security;
revoke all on public.push_devices from anon, authenticated;

create table if not exists public.notification_deliveries (
  id bigserial primary key,
  alert_id bigint not null references public.patient_alerts(id) on delete cascade,
  device_id bigint references public.push_devices(id) on delete set null,
  channel text not null check (channel in ('PUSH','SMS','WHATSAPP','IN_APP')),
  status text not null default 'PENDING' check (status in ('PENDING','SENT','DELIVERED','FAILED','ACKNOWLEDGED')),
  provider_message_id text,
  attempts int not null default 0,
  last_error text,
  sent_at timestamptz,
  delivered_at timestamptz,
  acknowledged_at timestamptz,
  created_at timestamptz not null default now(),
  unique(alert_id, device_id, channel)
);
create index if not exists notification_deliveries_pending_idx on public.notification_deliveries(status, created_at);
alter table public.notification_deliveries enable row level security;
revoke all on public.notification_deliveries from anon, authenticated;

alter table public.patient_alerts add column if not exists delivery_status text not null default 'PENDING'
  check (delivery_status in ('PENDING','SENT','DELIVERED','FAILED','ACKNOWLEDGED'));
alter table public.patient_alerts add column if not exists delivery_attempted_at timestamptz;
alter table public.patient_alerts add column if not exists acknowledged_at timestamptz;

create or replace function public.register_push_device(p_provider text, p_token text, p_platform text)
returns bigint language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); device_id bigint;
begin
  if uid is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if length(trim(p_token)) < 16 then raise exception 'INVALID_PUSH_TOKEN'; end if;
  insert into push_devices(user_id, provider, token, platform) values (uid, upper(p_provider), p_token, p_platform)
  on conflict (provider, token) do update set user_id = excluded.user_id, is_active = true, last_seen_at = now(), platform = excluded.platform
  returning id into device_id;
  return device_id;
end $$;

create or replace function public.unregister_push_device(p_token text)
returns void language sql security definer set search_path = public as $$
  update push_devices set is_active = false where user_id = auth.uid() and token = p_token
$$;

create or replace function public.acknowledge_notification(p_delivery_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  update notification_deliveries d set status = 'ACKNOWLEDGED', acknowledged_at = now()
   where d.id = p_delivery_id and exists (select 1 from patient_alerts a where a.id = d.alert_id and a.patient_id = auth.uid());
  update patient_alerts a set delivery_status = 'ACKNOWLEDGED', acknowledged_at = now()
   where a.id = (select alert_id from notification_deliveries where id = p_delivery_id)
     and a.patient_id = auth.uid();
end $$;

create or replace function internal.enqueue_alert_deliveries()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into notification_deliveries(alert_id, device_id, channel)
    select new.id, d.id, 'PUSH' from push_devices d where d.user_id = new.patient_id and d.is_active
    on conflict do nothing;
  return new;
end $$;
drop trigger if exists patient_alert_delivery_enqueue on public.patient_alerts;
create trigger patient_alert_delivery_enqueue after insert on public.patient_alerts
  for each row execute function internal.enqueue_alert_deliveries();

-- Only a delivered notification can satisfy the automatic-settlement safety gate.
-- Existing installations without a registered push device retain the established in-app behavior.
create or replace function internal.can_auto_settle(p_appt bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (
    select 1 from notification_deliveries d join patient_alerts a on a.id = d.alert_id
    where a.appointment_id = p_appt and a.type = 'COMPLETION_CHECK' and d.status not in ('DELIVERED','ACKNOWLEDGED')
  )
$$;

-- ─────────────────────────────────────────────────────────────────────────────
-- Therapist credential evidence and expiry
-- ─────────────────────────────────────────────────────────────────────────────
alter table public.doctor_profiles add column if not exists license_expires_at date;
alter table public.doctor_profiles add column if not exists credential_review_due_at date;
alter table public.doctor_profiles add column if not exists verification_notes text;
create table if not exists public.credential_reviews (
  id bigserial primary key,
  doctor_id uuid not null references public.doctor_profiles(user_id) on delete cascade,
  reviewer_id uuid not null references public.profiles(id),
  decision text not null check (decision in ('APPROVED','REJECTED','NEEDS_MORE_INFO','SUSPENDED')),
  evidence jsonb not null default '{}'::jsonb,
  notes text not null,
  reviewed_at timestamptz not null default now()
);
create index if not exists credential_reviews_doctor_idx on credential_reviews(doctor_id, reviewed_at desc);
alter table public.credential_reviews enable row level security;
revoke all on public.credential_reviews from anon, authenticated;

create or replace function public.admin_record_credential_review(
  p_doctor_id uuid, p_decision text, p_notes text, p_evidence jsonb default '{}'::jsonb,
  p_license_expires_at date default null, p_review_due_at date default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not internal.has_admin_permission('VERIFICATION_REVIEW') then raise exception 'FORBIDDEN'; end if;
  if length(trim(coalesce(p_notes, ''))) < 5 then raise exception 'REVIEW_NOTES_REQUIRED'; end if;
  if p_decision not in ('APPROVED','REJECTED','NEEDS_MORE_INFO','SUSPENDED') then raise exception 'INVALID_REVIEW_DECISION'; end if;
  insert into credential_reviews(doctor_id, reviewer_id, decision, evidence, notes)
    values (p_doctor_id, auth.uid(), p_decision, coalesce(p_evidence, '{}'::jsonb), trim(p_notes));
  update doctor_profiles set verification_status = case p_decision
    when 'APPROVED' then 'APPROVED'::verification_status
    when 'REJECTED' then 'REJECTED'::verification_status
    else verification_status
  end,
    license_expires_at = coalesce(p_license_expires_at, license_expires_at),
    credential_review_due_at = coalesce(p_review_due_at, current_date + interval '365 days'),
    verification_notes = trim(p_notes), verified_by = auth.uid(), verified_at = now()
    where user_id = p_doctor_id;
  insert into admin_audit_events(actor_id, action, target_type, target_id, metadata)
    values (auth.uid(), 'CREDENTIAL_REVIEW', 'DOCTOR', p_doctor_id::text, jsonb_build_object('decision', p_decision));
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- Duplicate-resistant top-up reconciliation
-- ─────────────────────────────────────────────────────────────────────────────
alter table public.topup_requests add column if not exists normalized_txn_reference text;
update public.topup_requests set normalized_txn_reference = lower(regexp_replace(trim(txn_reference), '\\s+', '', 'g'))
 where normalized_txn_reference is null;
create unique index if not exists topup_normalized_reference_idx on public.topup_requests(normalized_txn_reference);
create or replace function internal.normalize_topup_reference()
returns trigger language plpgsql as $$
begin
  new.normalized_txn_reference := lower(regexp_replace(trim(new.txn_reference), '\\s+', '', 'g'));
  return new;
end $$;
drop trigger if exists normalize_topup_reference on public.topup_requests;
create trigger normalize_topup_reference before insert or update of txn_reference on public.topup_requests
  for each row execute function internal.normalize_topup_reference();

-- ─────────────────────────────────────────────────────────────────────────────
-- Safety incidents and emergency screening
-- ─────────────────────────────────────────────────────────────────────────────
create table if not exists public.safety_incidents (
  id bigserial primary key,
  reporter_id uuid not null references public.profiles(id),
  appointment_id bigint references public.appointments(id),
  severity text not null check (severity in ('LOW','MEDIUM','HIGH','EMERGENCY')),
  category text not null check (category in ('MEDICAL_EMERGENCY','SAFEGUARDING','BEHAVIOUR','NO_SHOW','INJURY','OTHER')),
  details text not null check (length(trim(details)) between 5 and 4000),
  status text not null default 'OPEN' check (status in ('OPEN','IN_REVIEW','ESCALATED','RESOLVED')),
  assigned_to uuid references public.profiles(id),
  resolution text,
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index if not exists safety_incidents_queue_idx on safety_incidents(status, severity, created_at);
alter table public.safety_incidents enable row level security;
revoke all on public.safety_incidents from anon, authenticated;

create or replace function public.report_safety_incident(
  p_appointment_id bigint, p_severity text, p_category text, p_details text)
returns bigint language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); incident_id bigint;
begin
  if uid is null then raise exception 'NOT_AUTHENTICATED'; end if;
  if p_severity = 'EMERGENCY' then
    raise notice 'EMERGENCY_REPORTED: contact local emergency services immediately';
  end if;
  if p_appointment_id is not null and not exists (select 1 from appointments where id = p_appointment_id and (patient_id = uid or doctor_id = uid)) then
    raise exception 'FORBIDDEN';
  end if;
  insert into safety_incidents(reporter_id, appointment_id, severity, category, details)
    values (uid, p_appointment_id, p_severity, p_category, trim(p_details)) returning id into incident_id;
  return incident_id;
end $$;

-- Admin-only queue access is deliberately permission-scoped.
create or replace function public.admin_safety_queue()
returns setof safety_incidents language sql security definer set search_path = public as $$
  select * from safety_incidents where internal.has_admin_permission('SAFETY_REVIEW') and status <> 'RESOLVED'
  order by case severity when 'EMERGENCY' then 1 when 'HIGH' then 2 when 'MEDIUM' then 3 else 4 end, created_at
$$;

revoke all on all functions in schema internal from public, anon, authenticated;

-- ─────────────────────────────────────────────────────────────────────────────
-- Health-data minimisation and notification safety gates
-- ─────────────────────────────────────────────────────────────────────────────
drop function if exists public.get_lead_feed();
create or replace function public.get_lead_feed()
returns table (post_id bigint, patient_first_name text, area_name text, condition_text text,
               condition_tag text, patient_gender text, preferred_slot text, preferred_date date, offered_rate int,
               lead_fee int, distance_km numeric, posted_at timestamptz, expires_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare d doctor_profiles; bal int;
begin
  d := internal.require_doctor(true);
  if not d.is_accepting_leads then return; end if;
  select available_balance into bal from wallets where doctor_id = d.user_id;
  return query
  select p.id, split_part(p.patient_name, ' ', 1), a.name,
         p.condition_text, p.condition_tag, p.patient_gender, p.preferred_slot, p.preferred_date, p.offered_rate,
         (case when l.doctor_id is not null then 0 else p.lead_fee end)::int,
         round(internal.haversine_km(d.base_lat, d.base_lng, coalesce(p.lat, a.lat), coalesce(p.lng, a.lng)), 1),
         p.created_at, p.expires_at
    from patient_posts p
    left join areas a on a.id = p.area_id
    left join doctor_patient_links l on l.doctor_id = d.user_id and l.patient_id = p.patient_id
   where p.status = 'POSTED' and p.expires_at > now()
     and p.city_id = d.city_id and internal.doctor_covers(d.user_id, p.id)
     and (case when l.doctor_id is not null then 0 else p.lead_fee end) <= coalesce(bal, 0)
   order by p.created_at desc;
end $$;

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
        'id', a.patient_id, 'name', coalesce(p.patient_name, pp.full_name),
        'phone', coalesce(p.contact_phone, '+' || pp.phone), 'gender', coalesce(p.patient_gender, ident.gender)),
    'post', case when p.id is null then null else jsonb_build_object(
        'condition_text', p.condition_text, 'condition_tag', p.condition_tag,
        'preferred_slot', p.preferred_slot, 'preferred_date', p.preferred_date,
        'offered_rate', p.offered_rate, 'address_note', p.address_note,
        'medical_history', case when public.is_admin() or a.doctor_id = auth.uid() or a.patient_id = auth.uid() then p.medical_history end,
        'city', c.name, 'area', ar.name, 'lat', coalesce(p.lat, ar.lat), 'lng', coalesce(p.lng, ar.lng)) end,
    'identity', case when public.is_admin() and ident.user_id is not null then jsonb_build_object(
        'gender', ident.gender, 'cnic_number', ident.cnic_number, 'cnic_front_path', ident.cnic_front_path) end,
    'doctor', jsonb_build_object(
        'id', a.doctor_id, 'name', d.full_name, 'phone', '+' || dp.phone,
        'degree', d.degree_title, 'experience_years', d.experience_years, 'gender', d.gender),
    'pending_alert', (select jsonb_build_object('id', al.id, 'type', al.type, 'sent_at', al.sent_at)
                        from patient_alerts al where al.appointment_id = a.id and al.response is null and al.closed_at is null
                        order by al.sent_at desc limit 1),
    'open_flags', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'type', f.type, 'details', f.details, 'created_at', f.created_at) order by f.created_at)
                              from ops_flags f where f.appointment_id = a.id and f.is_open), '[]'::jsonb),
    'dispute', (select jsonb_build_object('id', ds.id, 'reason', ds.reason, 'description', ds.description,
                                          'resolution', ds.resolution, 'raised_by_doctor', ds.raised_by = a.doctor_id, 'created_at', ds.created_at)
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

create or replace function internal.run_scheduled_jobs()
returns jsonb language plpgsql security definer set search_path = public as $$
declare n_expired int; n_arrival int; n_reask int; n_noresp int; n_stale int; n_auto int := 0; r record;
begin
  update patient_posts set status = 'EXPIRED' where status = 'POSTED' and expires_at <= now();
  get diagnostics n_expired = row_count;

  insert into patient_alerts (appointment_id, patient_id, type)
  select a.id, a.patient_id, 'ARRIVAL_CHECK' from appointments a
   where a.status = 'CALL_CONFIRMED' and a.scheduled_at <= now()
     and not exists (select 1 from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK');
  get diagnostics n_arrival = row_count;

  insert into patient_alerts (appointment_id, patient_id, type)
  select a.id, a.patient_id, 'ARRIVAL_CHECK' from appointments a
   where a.status = 'CALL_CONFIRMED'
     and not exists (select 1 from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK' and x.response is null and x.closed_at is null)
     and (select x.response from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK' order by x.sent_at desc limit 1) = 'NOT_YET'
     and (select max(x.responded_at) from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK') <= now() - interval '15 minutes'
     and (select count(*) from patient_alerts x where x.appointment_id = a.id and x.type = 'ARRIVAL_CHECK') < 4;
  get diagnostics n_reask = row_count;

  insert into ops_flags (appointment_id, type, details)
  select distinct x.appointment_id, 'ARRIVAL_NO_RESPONSE'::flag_type, 'Patient has not answered the arrival check for 30+ min'
    from patient_alerts x join appointments a on a.id = x.appointment_id
   where x.type = 'ARRIVAL_CHECK' and x.response is null and x.closed_at is null
     and x.sent_at <= now() - interval '30 minutes' and a.status = 'CALL_CONFIRMED'
     and not exists (select 1 from ops_flags f where f.appointment_id = x.appointment_id and f.type = 'ARRIVAL_NO_RESPONSE');
  get diagnostics n_noresp = row_count;

  for r in select id from appointments where status = 'COMPLETED' and ended_at <= now() - interval '24 hours'
    and internal.can_auto_settle(id) loop
    perform internal.settle(r.id, 'Auto-settled: delivered completion notification unanswered within 24h');
    insert into ops_flags (appointment_id, type, details)
    values (r.id, 'COMPLETION_NO_RESPONSE', 'Auto-settled after delivered completion notification without patient confirmation')
    on conflict (appointment_id, type) where is_open do nothing;
    n_auto := n_auto + 1;
  end loop;

  insert into ops_flags (appointment_id, type, details)
  select a.id, 'STALE_ACCEPTANCE', 'Appointment form not submitted within 2 hours of accepting'
    from appointments a where a.status = 'ACCEPTED' and a.created_at <= now() - interval '2 hours'
    and not exists (select 1 from ops_flags f where f.appointment_id = a.id and f.type = 'STALE_ACCEPTANCE');
  get diagnostics n_stale = row_count;
  return jsonb_build_object('expired_posts', n_expired, 'arrival_alerts', n_arrival, 'arrival_reasks', n_reask,
    'no_response_flags', n_noresp, 'auto_settled', n_auto, 'stale_flags', n_stale);
end $$;

revoke all on all functions in schema internal from public, anon, authenticated;
