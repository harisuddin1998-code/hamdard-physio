-- Hum-Dard Multi-Specialty foundation.
-- Additive/backward-compatible: legacy physiotherapist rows keep working and
-- existing appointment, wallet, refund and lead state machines are preserved.

create table if not exists public.professional_categories (
  id bigserial primary key,
  name text not null unique,
  slug text not null unique,
  description text,
  is_enabled boolean not null default false,
  requires_license boolean not null default true,
  clinical_review_required boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.professional_categories(name, slug, is_enabled, requires_license, clinical_review_required)
values
 ('General Physicians','general-physicians',false,true,true),
 ('Specialist Doctors','specialist-doctors',false,true,true),
 ('Registered Nurses','registered-nurses',false,true,true),
 ('Physiotherapists','physiotherapists',true,true,true),
 ('Psychiatrists','psychiatrists',false,true,true),
 ('Clinical Psychologists','clinical-psychologists',false,true,true),
 ('Caregivers','caregivers',false,false,true),
 ('Dietitians and Nutritionists','dietitians-nutritionists',false,true,true),
 ('Licensed Diagnostic Laboratory Partners','diagnostic-laboratories',false,true,true),
 ('Rehabilitation Specialists','rehabilitation-specialists',false,true,true)
on conflict (slug) do nothing;

create table if not exists public.service_catalogue (
  id bigserial primary key,
  category_id bigint not null references public.professional_categories(id) on delete cascade,
  name text not null,
  slug text not null unique,
  description text,
  qualifications text,
  visit_duration_minutes int check (visit_duration_minutes between 15 and 1440),
  indicative_min_rate int check (indicative_min_rate >= 0),
  indicative_max_rate int check (indicative_max_rate >= indicative_min_rate),
  is_enabled boolean not null default false,
  allowed_appointment_types text[] not null default '{HOME_VISIT}',
  required_credential_types text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(category_id, name)
);

insert into public.service_catalogue(category_id,name,slug,description,qualifications,visit_duration_minutes,indicative_min_rate,indicative_max_rate,is_enabled,allowed_appointment_types)
select id,'Home physiotherapy visit','physiotherapy-home-visit','In-home physiotherapy assessment and treatment','DPT/BSPT or recognised equivalent',60,1500,50000,true,'{HOME_VISIT,RECURRING_SESSION}'
from professional_categories where slug='physiotherapists'
on conflict (slug) do nothing;

create table if not exists public.professional_profiles (
  professional_id uuid primary key references public.doctor_profiles(user_id) on delete cascade,
  category_id bigint not null references public.professional_categories(id),
  registration_number text,
  registration_authority text,
  scope_of_practice text,
  consultation_modes text[] not null default '{HOME_VISIT}',
  consent_to_background_check boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into professional_profiles(professional_id, category_id, scope_of_practice, consent_to_background_check)
select d.user_id, c.id, 'Physiotherapy services', true
from doctor_profiles d cross join professional_categories c
where c.slug='physiotherapists'
on conflict (professional_id) do nothing;

create table if not exists public.professional_specializations (
  id bigserial primary key,
  category_id bigint not null references public.professional_categories(id) on delete cascade,
  name text not null,
  is_enabled boolean not null default true,
  unique(category_id, name)
);

create table if not exists public.professional_service_offerings (
  professional_id uuid not null references public.professional_profiles(professional_id) on delete cascade,
  service_id bigint not null references public.service_catalogue(id) on delete cascade,
  is_enabled boolean not null default true,
  primary key(professional_id, service_id)
);

create table if not exists public.credential_requirements (
  id bigserial primary key,
  category_id bigint not null references public.professional_categories(id) on delete cascade,
  credential_type text not null,
  is_required boolean not null default true,
  expiry_required boolean not null default true,
  reviewer_checklist text[] not null default '{}',
  unique(category_id, credential_type)
);

create table if not exists public.professional_credentials (
  id bigserial primary key,
  professional_id uuid not null references public.professional_profiles(professional_id) on delete cascade,
  requirement_id bigint references public.credential_requirements(id),
  credential_type text not null,
  registration_number text,
  issued_at date,
  expires_at date,
  document_path text,
  verification_status text not null default 'PENDING' check (verification_status in ('PENDING','APPROVED','REJECTED','EXPIRED')),
  reviewer_id uuid references public.profiles(id),
  reviewer_evidence jsonb not null default '{}'::jsonb,
  reviewed_at timestamptz,
  unique(professional_id, credential_type)
);
create index if not exists professional_credentials_expiry_idx on professional_credentials(expires_at, verification_status);

create table if not exists public.professional_availability (
  id bigserial primary key,
  professional_id uuid not null references public.professional_profiles(professional_id) on delete cascade,
  weekday smallint not null check (weekday between 0 and 6),
  starts_at time not null,
  ends_at time not null,
  consultation_mode text not null,
  is_enabled boolean not null default true,
  check (ends_at > starts_at)
);

create table if not exists public.service_pricing (
  id bigserial primary key,
  service_id bigint not null references public.service_catalogue(id) on delete cascade,
  professional_id uuid references public.professional_profiles(professional_id) on delete cascade,
  min_rate int not null check (min_rate >= 0),
  max_rate int not null check (max_rate >= min_rate),
  unique(service_id, professional_id)
);

create table if not exists public.category_lead_fees (
  category_id bigint not null references public.professional_categories(id) on delete cascade,
  service_id bigint references public.service_catalogue(id) on delete cascade,
  fee int not null check (fee >= 0),
  is_enabled boolean not null default true,
  primary key(category_id, service_id)
);

create table if not exists public.consultation_modes (
  code text primary key,
  label text not null,
  is_enabled boolean not null default true
);
insert into consultation_modes(code,label) values
 ('HOME_VISIT','Home visit'),('ONLINE','Online consultation'),('CLINIC','Clinic appointment')
on conflict (code) do nothing;

alter table public.patient_posts add column if not exists category_id bigint references professional_categories(id);
alter table public.patient_posts add column if not exists service_id bigint references service_catalogue(id);
alter table public.patient_posts add column if not exists appointment_type text;
alter table public.patient_posts add column if not exists consultation_mode text;
alter table public.patient_posts add column if not exists family_member_consent boolean not null default false;
alter table public.patient_posts add column if not exists emergency_screened boolean not null default false;
alter table public.appointments add column if not exists category_id bigint references professional_categories(id);
alter table public.appointments add column if not exists service_id bigint references service_catalogue(id);
alter table public.appointments add column if not exists appointment_type text;
alter table public.appointments add column if not exists consultation_mode text;

alter table public.professional_categories enable row level security;
alter table public.service_catalogue enable row level security;
alter table public.consultation_modes enable row level security;
drop policy if exists categories_enabled_read on public.professional_categories;
drop policy if exists services_enabled_read on public.service_catalogue;
drop policy if exists modes_enabled_read on public.consultation_modes;
create policy categories_enabled_read on public.professional_categories for select to anon, authenticated using (is_enabled or public.is_admin());
create policy services_enabled_read on public.service_catalogue for select to anon, authenticated using (is_enabled or public.is_admin());
create policy modes_enabled_read on public.consultation_modes for select to anon, authenticated using (is_enabled or public.is_admin());
revoke insert, update, delete on public.professional_categories, public.service_catalogue, public.consultation_modes from anon, authenticated;
revoke all on public.professional_profiles, public.professional_specializations, public.professional_service_offerings, public.credential_requirements, public.professional_credentials, public.professional_availability, public.service_pricing, public.category_lead_fees from anon, authenticated;

create or replace function internal.specialty_matches(p_professional uuid, p_post bigint)
returns boolean language sql stable security definer set search_path=public as $$
  select exists (
    select 1 from patient_posts p
    where p.id=p_post and (p.category_id is null or exists (
      select 1 from professional_profiles pp
      where pp.professional_id=p_professional and pp.category_id=p.category_id
        and (p.service_id is null or exists (select 1 from professional_service_offerings o where o.professional_id=p_professional and o.service_id=p.service_id and o.is_enabled))
    ))
  )
$$;

create or replace function internal.service_lead_fee(p_category bigint, p_service bigint, p_rate int)
returns int language sql stable security definer set search_path=public as $$
  select coalesce((select fee from category_lead_fees where category_id=p_category and (service_id=p_service or service_id is null) and is_enabled order by service_id nulls last limit 1), internal.lead_fee_for(p_rate))
$$;

create or replace function public.create_specialty_post(
  p_patient_name text, p_category_id bigint, p_service_id bigint, p_appointment_type text,
  p_consultation_mode text, p_city_id int, p_area_id int, p_lat numeric, p_lng numeric,
  p_address_note text, p_condition_text text, p_condition_tag text, p_preferred_slot text,
  p_preferred_date date, p_offered_rate int, p_family_member_consent boolean default false,
  p_emergency_screened boolean default false)
returns bigint language plpgsql security definer set search_path=public as $$
declare uid uuid; ph text; new_id bigint; svc service_catalogue; cat professional_categories;
begin
  uid := internal.require_role('PATIENT');
  select * into cat from professional_categories where id=p_category_id and is_enabled;
  if not found then raise exception 'CATEGORY_UNAVAILABLE'; end if;
  select * into svc from service_catalogue where id=p_service_id and category_id=p_category_id and is_enabled;
  if not found then raise exception 'SERVICE_UNAVAILABLE'; end if;
  if p_appointment_type is null or not (p_appointment_type = any(svc.allowed_appointment_types)) then raise exception 'APPOINTMENT_TYPE_NOT_ALLOWED'; end if;
  if p_consultation_mode is null or not (p_consultation_mode = any(coalesce((select consultation_modes from professional_profiles where category_id=p_category_id limit 1), '{HOME_VISIT}'::text[]))) then raise exception 'CONSULTATION_MODE_INVALID'; end if;
  if not p_emergency_screened then raise exception 'EMERGENCY_SCREENING_REQUIRED'; end if;
  select phone into ph from profiles where id=uid;
  if ph is null then raise exception 'PHONE_NOT_VERIFIED'; end if;
  if p_area_id is not null and not exists(select 1 from areas where id=p_area_id and city_id=p_city_id) then raise exception 'INVALID_AREA'; end if;
  insert into patient_posts(patient_id,patient_name,contact_phone,city_id,area_id,lat,lng,address_note,condition_text,condition_tag,preferred_slot,preferred_date,offered_rate,lead_fee,category_id,service_id,appointment_type,consultation_mode,family_member_consent,emergency_screened)
  values(uid,trim(p_patient_name),'+'||ph,p_city_id,p_area_id,p_lat,p_lng,p_address_note,trim(p_condition_text),p_condition_tag,p_preferred_slot,p_preferred_date,p_offered_rate,internal.service_lead_fee(p_category_id,p_service_id,p_offered_rate),p_category_id,p_service_id,p_appointment_type,p_consultation_mode,p_family_member_consent,p_emergency_screened)
  returning id into new_id;
  return new_id;
end $$;

-- Rebuild the legacy feed contract with one extra server-side qualification gate;
-- return columns are unchanged for old Flutter clients.
drop function if exists public.get_lead_feed();
create function public.get_lead_feed()
returns table(post_id bigint,patient_first_name text,area_name text,condition_text text,condition_tag text,preferred_slot text,preferred_date date,offered_rate int,lead_fee int,distance_km numeric,posted_at timestamptz,expires_at timestamptz)
language plpgsql stable security definer set search_path=public as $$
declare d doctor_profiles; bal int;
begin
 d:=internal.require_doctor(true); if not d.is_accepting_leads then return; end if;
 select available_balance into bal from wallets where doctor_id=d.user_id;
 return query select p.id,split_part(p.patient_name,' ',1),a.name,p.condition_text,p.condition_tag,p.preferred_slot,p.preferred_date,p.offered_rate,(case when l.doctor_id is not null then 0 else p.lead_fee end)::int,round(internal.haversine_km(d.base_lat,d.base_lng,coalesce(p.lat,a.lat),coalesce(p.lng,a.lng)),1),p.created_at,p.expires_at
 from patient_posts p left join areas a on a.id=p.area_id left join doctor_patient_links l on l.doctor_id=d.user_id and l.patient_id=p.patient_id
 where p.status='POSTED' and p.expires_at>now() and p.city_id=d.city_id and internal.doctor_covers(d.user_id,p.id) and internal.specialty_matches(d.user_id,p.id) and (case when l.doctor_id is not null then 0 else p.lead_fee end)<=coalesce(bal,0)
 order by p.created_at desc;
end $$;

-- Acceptance is the second server-side gate; a hidden/forged request cannot bypass qualification.
create or replace function public.accept_lead(p_post_id bigint)
returns bigint language plpgsql security definer set search_path=public as $$
declare d doctor_profiles; p patient_posts; linked boolean; fee int; sess int; appt_id bigint;
begin
 d:=internal.require_doctor(true); if not d.is_accepting_leads then raise exception 'NOT_ACCEPTING_LEADS'; end if;
 update patient_posts set status='ACCEPTED',accepted_by=d.user_id,accepted_at=now() where id=p_post_id and status='POSTED' and expires_at>now() returning * into p;
 if not found then raise exception 'LEAD_TAKEN'; end if;
 if not internal.doctor_covers(d.user_id,p.id) then raise exception 'LEAD_NOT_IN_AREA'; end if;
 if not internal.specialty_matches(d.user_id,p.id) then raise exception 'SPECIALTY_MISMATCH'; end if;
 linked:=exists(select 1 from doctor_patient_links where doctor_id=d.user_id and patient_id=p.patient_id); fee:=case when linked then 0 else p.lead_fee end;
 select coalesce(max(session_number),0)+1 into sess from appointments where doctor_id=d.user_id and patient_id=p.patient_id and status='SETTLED';
 insert into appointments(post_id,patient_id,doctor_id,session_number,is_lead_session,lead_fee,agreed_rate,category_id,service_id,appointment_type,consultation_mode)
 values(p.id,p.patient_id,d.user_id,sess,not linked,fee,p.offered_rate,p.category_id,p.service_id,p.appointment_type,p.consultation_mode) returning id into appt_id;
 insert into appointment_status_history(appointment_id,from_status,to_status,actor_id,note) values(appt_id,null,'ACCEPTED',d.user_id,format('Lead accepted, fee Rs. %s on hold',fee));
 perform internal.wallet_post(d.user_id,'HOLD',fee,appt_id,null,format('Lead fee hold — post #%s',p.id)); return appt_id;
end $$;

create or replace function public.admin_upsert_category(p_id bigint,p_name text,p_slug text,p_description text,p_enabled boolean,p_requires_license boolean,p_clinical_review_required boolean)
returns bigint language plpgsql security definer set search_path=public as $$
declare out_id bigint;
begin if not internal.has_admin_permission('ADMIN_MANAGE') then raise exception 'FORBIDDEN'; end if;
 insert into professional_categories(id,name,slug,description,is_enabled,requires_license,clinical_review_required) values(p_id,trim(p_name),lower(trim(p_slug)),p_description,p_enabled,p_requires_license,p_clinical_review_required)
 on conflict(id) do update set name=excluded.name,slug=excluded.slug,description=excluded.description,is_enabled=excluded.is_enabled,requires_license=excluded.requires_license,clinical_review_required=excluded.clinical_review_required,updated_at=now() returning id into out_id;
 perform public.audit_admin_action('CATEGORY_UPDATED','CATEGORY',out_id::text,jsonb_build_object('enabled',p_enabled)); return out_id;
end $$;

create or replace function public.admin_upsert_service(p_id bigint,p_category_id bigint,p_name text,p_slug text,p_description text,p_qualifications text,p_duration int,p_min_rate int,p_max_rate int,p_enabled boolean,p_types text[],p_credentials text[])
returns bigint language plpgsql security definer set search_path=public as $$
declare out_id bigint;
begin if not internal.has_admin_permission('ADMIN_MANAGE') then raise exception 'FORBIDDEN'; end if;
 insert into service_catalogue(id,category_id,name,slug,description,qualifications,visit_duration_minutes,indicative_min_rate,indicative_max_rate,is_enabled,allowed_appointment_types,required_credential_types) values(p_id,p_category_id,trim(p_name),lower(trim(p_slug)),p_description,p_qualifications,p_duration,p_min_rate,p_max_rate,p_enabled,p_types,p_credentials)
 on conflict(id) do update set category_id=excluded.category_id,name=excluded.name,slug=excluded.slug,description=excluded.description,qualifications=excluded.qualifications,visit_duration_minutes=excluded.visit_duration_minutes,indicative_min_rate=excluded.indicative_min_rate,indicative_max_rate=excluded.indicative_max_rate,is_enabled=excluded.is_enabled,allowed_appointment_types=excluded.allowed_appointment_types,required_credential_types=excluded.required_credential_types,updated_at=now() returning id into out_id;
 perform public.audit_admin_action('SERVICE_UPDATED','SERVICE',out_id::text,jsonb_build_object('enabled',p_enabled)); return out_id;
end $$;

revoke all on all functions in schema internal from public, anon, authenticated;
