-- Production-grade credential verification primitives. Registration remains free.
alter table professional_credentials add column if not exists issuing_authority text;
alter table professional_credentials add column if not exists university text;
alter table professional_credentials add column if not exists qualification_name text;
alter table professional_credentials add column if not exists verification_portal_url text;
alter table professional_credentials add column if not exists reviewer_notes text;
alter table professional_credentials add column if not exists additional_documents_requested text;
alter table professional_credentials drop constraint if exists professional_credentials_verification_status_check;
update professional_credentials set verification_status='VERIFIED' where verification_status='APPROVED';
alter table professional_credentials add constraint professional_credentials_verification_status_check
  check (verification_status in ('PENDING','UNDER_REVIEW','ADDITIONAL_DOCUMENTS_REQUIRED','VERIFIED','REJECTED','EXPIRED','SUSPENDED'));
create unique index if not exists professional_registration_authority_number_idx
  on professional_credentials(lower(issuing_authority), lower(registration_number))
  where registration_number is not null and length(trim(registration_number)) > 0;

create table if not exists credential_audit_events (
  id bigserial primary key,
  credential_id bigint not null references professional_credentials(id) on delete restrict,
  actor_id uuid not null references profiles(id),
  from_status text,
  to_status text not null,
  evidence jsonb not null default '{}'::jsonb,
  notes text not null,
  created_at timestamptz not null default now()
);
create index if not exists credential_audit_credential_idx on credential_audit_events(credential_id, created_at desc);
alter table credential_audit_events enable row level security;
revoke all on credential_audit_events from anon, authenticated;

create table if not exists regulatory_compliance_records (
  id bigserial primary key,
  category_id bigint not null references professional_categories(id),
  province text not null,
  licence_name text not null,
  issuing_authority text not null,
  permitted_scope text not null,
  official_portal_url text,
  renewal_due_at date,
  status text not null default 'REVIEW_REQUIRED' check (status in ('REVIEW_REQUIRED','ACTIVE','EXPIRED','SUSPENDED')),
  reviewer_id uuid references profiles(id),
  evidence jsonb not null default '{}'::jsonb,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table regulatory_compliance_records enable row level security;
revoke all on regulatory_compliance_records from anon, authenticated;

insert into credential_requirements(category_id,credential_type,is_required,expiry_required,reviewer_checklist)
select c.id, v.credential_type, true, v.expiry_required, v.checklist
from (values
 ('general-physicians','PMDC_REGISTRATION',true,array['Verify registration on official PMDC portal']),
 ('general-physicians','MBBS_DEGREE',false,array['Check university and degree evidence']),
 ('doctors','PMDC_REGISTRATION',true,array['Verify registration on official PMDC portal']),
 ('doctors','MBBS_DEGREE',true,array['Check university and degree evidence']),
 ('specialist-doctors','PMDC_REGISTRATION',true,array['Verify registration on official PMDC portal']),
 ('specialist-doctors','POSTGRADUATE_SPECIALIZATION',true,array['Verify recognized postgraduate specialization']),
 ('registered-nurses','PNMC_REGISTRATION',true,array['Verify registration on official PNMC portal']),
 ('nurses','PNMC_REGISTRATION',true,array['Verify registration on official PNMC portal']),
 ('physiotherapists','DPT_DEGREE',true,array['Check DPT/BSPT evidence']),
 ('physiotherapists','AHPC_REGISTRATION',false,array['Verify applicable AHPC registration']),
 ('psychiatrists','PMDC_REGISTRATION',true,array['Verify registration on official PMDC portal']),
 ('psychiatrists','POSTGRADUATE_SPECIALIZATION',true,array['Verify recognized psychiatry specialization']),
 ('clinical-psychologists','CLINICAL_QUALIFICATION',true,array['Check academic and supervised clinical training']),
 ('psychologists','CLINICAL_QUALIFICATION',true,array['Check academic and supervised clinical training']),
 ('caregivers','IDENTITY',true,array['Verify identity document']),
 ('caregivers','TRAINING',true,array['Check relevant care training']),
 ('caregivers','REFERENCES',true,array['Check references and background review']),
 ('laboratory-services','HEALTHCARE_ESTABLISHMENT_LICENCE',true,array['Verify provincial healthcare establishment licence']),
 ('laboratory-services','AUTHORIZED_SCOPE',true,array['Check authorized service scope'])
 ,('diagnostic-laboratories','HEALTHCARE_ESTABLISHMENT_LICENCE',true,array['Verify provincial healthcare establishment licence'])
 ,('diagnostic-laboratories','AUTHORIZED_SCOPE',true,array['Check authorized service scope'])
) as v(slug,credential_type,expiry_required,checklist)
join professional_categories c on c.slug=v.slug
on conflict(category_id,credential_type) do nothing;

-- Preserve already-approved physiotherapists by carrying forward the existing
-- reviewed degree evidence; this does not approve any new professional.
insert into professional_credentials(professional_id,requirement_id,credential_type,qualification_name,document_path,verification_status,reviewed_at)
select d.user_id,r.id,'DPT_DEGREE',d.degree_title,d.degree_doc_path,'VERIFIED',coalesce(d.verified_at,now())
from doctor_profiles d
join professional_profiles pp on pp.professional_id=d.user_id
join professional_categories c on c.id=pp.category_id and c.slug='physiotherapists'
join credential_requirements r on r.category_id=c.id and r.credential_type='DPT_DEGREE'
where d.verification_status='APPROVED' and d.degree_doc_path is not null
on conflict(professional_id,credential_type) do nothing;

create or replace function public.submit_professional_credential(
  p_credential_type text, p_registration_number text, p_issuing_authority text,
  p_university text, p_qualification_name text, p_issued_at date, p_expires_at date,
  p_document_path text, p_verification_portal_url text default null)
returns bigint language plpgsql security definer set search_path=public as $$
declare uid uuid:=auth.uid(); pid uuid; cid bigint; existing bigint;
begin
  perform internal.require_role('DOCTOR');
  select professional_id into pid from professional_profiles where professional_id=uid;
  if pid is null then raise exception 'PROFESSIONAL_CATEGORY_REQUIRED'; end if;
  if p_document_path is null or not internal.owns_path(p_document_path,uid) then raise exception 'INVALID_DOCUMENT_PATH'; end if;
  if p_expires_at is not null and p_expires_at < current_date then raise exception 'CREDENTIAL_ALREADY_EXPIRED'; end if;
  select id into cid from professional_credentials where professional_id=uid and credential_type=upper(trim(p_credential_type));
  if exists(select 1 from professional_credentials where lower(coalesce(issuing_authority,''))=lower(trim(p_issuing_authority)) and lower(coalesce(registration_number,''))=lower(trim(p_registration_number)) and professional_id<>uid) then
    raise exception 'DUPLICATE_PROFESSIONAL_REGISTRATION';
  end if;
  insert into professional_credentials(professional_id,credential_type,registration_number,issuing_authority,university,qualification_name,issued_at,expires_at,document_path,verification_portal_url,verification_status)
  values(uid,upper(trim(p_credential_type)),nullif(trim(p_registration_number),''),nullif(trim(p_issuing_authority),''),nullif(trim(p_university),''),nullif(trim(p_qualification_name),''),p_issued_at,p_expires_at,p_document_path,p_verification_portal_url,'PENDING')
  on conflict(professional_id,credential_type) do update set registration_number=excluded.registration_number, issuing_authority=excluded.issuing_authority, university=excluded.university, qualification_name=excluded.qualification_name, issued_at=excluded.issued_at, expires_at=excluded.expires_at, document_path=excluded.document_path, verification_portal_url=excluded.verification_portal_url, verification_status='PENDING', reviewer_id=null, reviewed_at=null
  returning id into cid;
  return cid;
end $$;

create or replace function public.admin_credential_queue()
returns setof professional_credentials language sql security definer set search_path=public as $$
  select pc.* from professional_credentials pc
  where internal.has_admin_permission('VERIFICATION_REVIEW')
    and pc.verification_status in ('PENDING','UNDER_REVIEW','ADDITIONAL_DOCUMENTS_REQUIRED','REJECTED','EXPIRED','SUSPENDED')
  order by pc.id
$$;

create or replace function public.admin_review_professional_credential(
  p_credential_id bigint, p_status text, p_notes text, p_evidence jsonb default '{}'::jsonb,
  p_additional_documents text default null)
returns void language plpgsql security definer set search_path=public as $$
declare uid uuid:=auth.uid(); old_status text; expires date;
begin
  if not internal.has_admin_permission('VERIFICATION_REVIEW') then raise exception 'FORBIDDEN'; end if;
  if p_status not in ('UNDER_REVIEW','ADDITIONAL_DOCUMENTS_REQUIRED','VERIFIED','REJECTED','EXPIRED','SUSPENDED') then raise exception 'INVALID_CREDENTIAL_STATUS'; end if;
  if length(trim(coalesce(p_notes,''))) < 5 then raise exception 'REVIEW_NOTES_REQUIRED'; end if;
  select verification_status,expires_at into old_status,expires from professional_credentials where id=p_credential_id for update;
  if old_status is null then raise exception 'CREDENTIAL_NOT_FOUND'; end if;
  if p_status='VERIFIED' and expires is not null and expires < current_date then raise exception 'CREDENTIAL_ALREADY_EXPIRED'; end if;
  update professional_credentials set verification_status=p_status, reviewer_id=uid, reviewer_evidence=coalesce(p_evidence,'{}'::jsonb), reviewer_notes=trim(p_notes), additional_documents_requested=nullif(trim(p_additional_documents),''), reviewed_at=now() where id=p_credential_id;
  insert into credential_audit_events(credential_id,actor_id,from_status,to_status,evidence,notes) values(p_credential_id,uid,old_status,p_status,coalesce(p_evidence,'{}'::jsonb),trim(p_notes));
  insert into admin_audit_events(actor_id,action,target_type,target_id,metadata) values(uid,'CREDENTIAL_STATUS_CHANGE','PROFESSIONAL_CREDENTIAL',p_credential_id::text,jsonb_build_object('from',old_status,'to',p_status));
end $$;

create or replace function internal.professional_eligible(p_professional uuid, p_category bigint)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from doctor_profiles d join professional_profiles pp on pp.professional_id=d.user_id where d.user_id=p_professional and d.verification_status='APPROVED' and pp.category_id=p_category)
  and not exists(select 1 from credential_requirements r where r.category_id=p_category and r.is_required and not exists(select 1 from professional_credentials pc where pc.professional_id=p_professional and pc.credential_type=r.credential_type and pc.verification_status='VERIFIED' and (pc.expires_at is null or pc.expires_at>=current_date)));
$$;

create or replace function public.professional_verified_badge(p_professional uuid)
returns table(display_name text, category_name text, verification_label text, verified_since timestamptz)
language sql stable security definer set search_path=public as $$
  select d.full_name,c.name,'Verified professional',d.verified_at
  from doctor_profiles d join professional_profiles pp on pp.professional_id=d.user_id
  join professional_categories c on c.id=pp.category_id
  where d.user_id=p_professional and internal.professional_eligible(d.user_id,c.id)
$$;

create or replace function public.admin_credential_expiry_queue()
returns setof professional_credentials language sql security definer set search_path=public as $$
  select pc.* from professional_credentials pc
  where internal.has_admin_permission('VERIFICATION_REVIEW')
    and pc.expires_at is not null and pc.expires_at between current_date and current_date + 30
    and pc.verification_status='VERIFIED'
  order by pc.expires_at
$$;

create or replace function internal.specialty_matches(p_professional uuid, p_post bigint)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from patient_posts p where p.id=p_post and (p.category_id is null or (internal.professional_eligible(p_professional,p.category_id) and exists(select 1 from professional_profiles pp where pp.professional_id=p_professional and pp.category_id=p.category_id and (p.service_id is null or exists(select 1 from professional_service_offerings o where o.professional_id=p_professional and o.service_id=p.service_id and o.is_enabled))))));
$$;

revoke all on function public.submit_professional_credential(text,text,text,text,text,date,date,text,text), public.professional_verified_badge(uuid), public.admin_credential_queue(), public.admin_credential_expiry_queue(), public.admin_review_professional_credential(bigint,text,text,jsonb,text) from public,anon;
grant execute on function public.submit_professional_credential(text,text,text,text,text,date,date,text,text), public.professional_verified_badge(uuid), public.admin_credential_queue(), public.admin_credential_expiry_queue(), public.admin_review_professional_credential(bigint,text,text,jsonb,text) to authenticated;
