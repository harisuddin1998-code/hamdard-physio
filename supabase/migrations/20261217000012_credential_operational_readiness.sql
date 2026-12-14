-- Credential operational readiness: clinical reviewer scope and expiry reminders.
update credential_requirements r set is_required=true
where r.credential_type='AHPC_REGISTRATION'
  and exists(select 1 from professional_categories c where c.id=r.category_id and c.slug='physiotherapists');

create table if not exists clinical_reviewers (
  admin_id uuid primary key references profiles(id) on delete cascade,
  category_ids bigint[] not null default '{}',
  granted_by uuid references profiles(id),
  created_at timestamptz not null default now()
);
alter table clinical_reviewers enable row level security;
revoke all on clinical_reviewers from anon, authenticated;

create table if not exists credential_expiry_reminders (
  id bigserial primary key,
  credential_id bigint not null references professional_credentials(id) on delete cascade,
  days_before smallint not null check (days_before in (30,15,7,1)),
  due_on date not null,
  status text not null default 'PENDING' check (status in ('PENDING','QUEUED','SENT','FAILED')),
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique(credential_id,days_before)
);
alter table credential_expiry_reminders enable row level security;
revoke all on credential_expiry_reminders from anon, authenticated;

create or replace function public.admin_grant_clinical_reviewer(p_admin_id uuid, p_category_ids bigint[])
returns void language plpgsql security definer set search_path=public as $$
begin
  if not internal.has_admin_permission('ADMIN_MANAGE') then raise exception 'FORBIDDEN'; end if;
  if not exists(select 1 from profiles where id=p_admin_id and role='ADMIN' and is_active) then raise exception 'ADMIN_NOT_FOUND'; end if;
  insert into clinical_reviewers(admin_id,category_ids,granted_by) values(p_admin_id,coalesce(p_category_ids,'{}'),auth.uid())
  on conflict(admin_id) do update set category_ids=excluded.category_ids, granted_by=auth.uid();
  insert into admin_audit_events(actor_id,action,target_type,target_id,metadata) values(auth.uid(),'GRANT_CLINICAL_REVIEWER','PROFILE',p_admin_id::text,jsonb_build_object('category_ids',p_category_ids));
end $$;

create or replace function public.admin_credential_checklist(p_credential_id bigint)
returns table(requirement text, evidence_required text)
language plpgsql security definer set search_path=public as $$
declare uid uuid:=auth.uid();
begin
  if not internal.has_admin_permission('VERIFICATION_REVIEW') then raise exception 'FORBIDDEN'; end if;
  return query
    select r.requirement, coalesce(r.evidence_required,'')
      from professional_credentials pc
      join credential_requirements r on r.id=pc.requirement_id
     where pc.id=p_credential_id;
end $$;

create or replace function public.enqueue_credential_expiry_reminders()
returns integer language plpgsql security definer set search_path=public as $$
declare n integer;
begin
  insert into credential_expiry_reminders(credential_id,days_before,due_on)
  select pc.id,x.days,(pc.expires_at-x.days)::date
  from professional_credentials pc cross join (values(30),(15),(7),(1)) x(days)
  where pc.expires_at is not null and pc.verification_status='VERIFIED'
  on conflict(credential_id,days_before) do nothing;
  update credential_expiry_reminders set status='QUEUED'
  where status='PENDING' and due_on<=current_date;
  get diagnostics n=row_count;
  return n;
end $$;

-- pg_cron is optional on self-hosted installations. Never reference cron
-- statically when the extension is absent: a missing optional scheduler must
-- not prevent the API container from starting. The queue can be run by an
-- external worker until pg_cron is enabled.
do $$
begin
  if exists(select 1 from pg_namespace where nspname='cron') then
    begin
      execute 'select cron.unschedule(''humdard-credential-expiry-reminders'')';
    exception when others then null;
    end;
    begin
      execute 'select cron.schedule(''humdard-credential-expiry-reminders'', ''0 8 * * *'', ''select public.enqueue_credential_expiry_reminders()'')';
    exception when others then null;
    end;
  end if;
end $$;

create or replace function public.admin_review_professional_credential(
  p_credential_id bigint, p_status text, p_notes text, p_evidence jsonb default '{}'::jsonb,
  p_additional_documents text default null)
returns void language plpgsql security definer set search_path=public as $$
declare uid uuid:=auth.uid(); old_status text; expires date; cat bigint; checklist text[];
begin
  if not internal.has_admin_permission('VERIFICATION_REVIEW') then raise exception 'FORBIDDEN'; end if;
  select pc.verification_status,pc.expires_at,pp.category_id into old_status,expires,cat
  from professional_credentials pc join professional_profiles pp on pp.professional_id=pc.professional_id
  where pc.id=p_credential_id for update;
  if old_status is null then raise exception 'CREDENTIAL_NOT_FOUND'; end if;
  if p_status not in ('UNDER_REVIEW','ADDITIONAL_DOCUMENTS_REQUIRED','VERIFIED','REJECTED','EXPIRED','SUSPENDED') then raise exception 'INVALID_CREDENTIAL_STATUS'; end if;
  if length(trim(coalesce(p_notes,''))) < 5 then raise exception 'REVIEW_NOTES_REQUIRED'; end if;
  if p_status='VERIFIED' then
    if exists(select 1 from professional_categories c where c.id=cat and c.slug in ('doctors','general-physicians','specialist-doctors','registered-nurses','nurses','physiotherapists','psychiatrists','clinical-psychologists','psychologists','laboratory-services'))
       and not exists(select 1 from clinical_reviewers cr where cr.admin_id=uid and (cardinality(cr.category_ids)=0 or cat=any(cr.category_ids))) then
      raise exception 'CLINICAL_REVIEWER_REQUIRED';
    end if;
    select reviewer_checklist into checklist from credential_requirements r join professional_credentials pc on pc.requirement_id=r.id where pc.id=p_credential_id;
    if checklist is not null and exists(select 1 from unnest(checklist) item where coalesce(p_evidence->'checklist'->>item,'false') <> 'true') then raise exception 'REVIEW_CHECKLIST_REQUIRED'; end if;
    if expires is not null and expires<current_date then raise exception 'CREDENTIAL_ALREADY_EXPIRED'; end if;
  end if;
  update professional_credentials set verification_status=p_status, reviewer_id=uid, reviewer_evidence=coalesce(p_evidence,'{}'::jsonb), reviewer_notes=trim(p_notes), additional_documents_requested=nullif(trim(p_additional_documents),''), reviewed_at=now() where id=p_credential_id;
  insert into credential_audit_events(credential_id,actor_id,from_status,to_status,evidence,notes) values(p_credential_id,uid,old_status,p_status,coalesce(p_evidence,'{}'::jsonb),trim(p_notes));
  insert into admin_audit_events(actor_id,action,target_type,target_id,metadata) values(uid,'CREDENTIAL_STATUS_CHANGE','PROFESSIONAL_CREDENTIAL',p_credential_id::text,jsonb_build_object('from',old_status,'to',p_status));
end $$;

revoke all on function public.admin_grant_clinical_reviewer(uuid,bigint[]), public.enqueue_credential_expiry_reminders() from public,anon;
grant execute on function public.admin_grant_clinical_reviewer(uuid,bigint[]), public.enqueue_credential_expiry_reminders(), public.admin_credential_checklist(bigint) to authenticated;
