-- Humdard 2.0 category registration and settlement safety.
-- New categories may accept registrations, but only enabled services and
-- reviewed credentials may enter the lead feed.
insert into professional_categories(name, slug, is_enabled, requires_license, clinical_review_required)
values
  ('Doctors','doctors',false,true,true),
  ('Nurses','nurses',false,true,true),
  ('Psychologists','psychologists',false,true,true),
  ('Nutritionists','nutritionists',false,true,true),
  ('Laboratory Services','laboratory-services',false,true,true)
on conflict (slug) do nothing;

create or replace function public.registration_categories()
returns table(id bigint, name text, slug text, is_enabled boolean)
language sql stable security definer set search_path=public as $$
  select c.id,c.name,c.slug,c.is_enabled from professional_categories c order by c.name
$$;

insert into service_catalogue(category_id,name,slug,description,qualifications,visit_duration_minutes,indicative_min_rate,indicative_max_rate,is_enabled,allowed_appointment_types,required_credential_types)
select id, v.name, v.slug, v.description, v.qualifications, v.duration, v.min_rate, v.max_rate, false, v.modes, v.credentials
from (values
 ('Specialist doctor consultation','specialist-doctor-consultation','Consultation with a reviewed medical specialist','Relevant specialist qualification and medical registration',45,2500,30000,'{ONLINE,HOME_VISIT}'::text[],'{MEDICAL_LICENSE,SPECIALIST_REGISTRATION}'::text[],'specialist-doctors'),
 ('Registered nurse home care','registered-nurse-home-care','Nursing support within an approved care plan','Nursing council registration and scope review',120,1500,25000,'{HOME_VISIT}'::text[],'{NURSING_LICENSE,BACKGROUND_CHECK}'::text[],'nurses'),
 ('Psychologist consultation','psychologist-consultation','Confidential psychological support','Recognised psychology qualification and licence',45,2000,15000,'{ONLINE,HOME_VISIT}'::text[],'{PROFESSIONAL_LICENSE,QUALIFICATION}'::text[],'psychologists'),
 ('Nutrition consultation','nutrition-consultation','Evidence-informed nutrition guidance','Recognised nutrition qualification',45,1500,10000,'{ONLINE,HOME_VISIT}'::text[],'{QUALIFICATION}'::text[],'nutritionists'),
 ('Home sample collection','home-sample-collection','Collection by a licensed laboratory partner','Licensed laboratory partner and chain-of-custody process',30,500,5000,'{HOME_VISIT}'::text[],'{LAB_LICENSE,IDENTITY}'::text[],'laboratory-services')
) as v(name,slug,description,qualifications,duration,min_rate,max_rate,modes,credentials,category_slug)
join professional_categories c on c.slug=v.category_slug
on conflict (slug) do nothing;

-- Category selection is separate from the legacy registration RPC so old clients remain compatible.
create or replace function public.set_professional_category(p_category_id bigint, p_specialization text default null)
returns void language plpgsql security definer set search_path=public as $$
declare uid uuid := auth.uid(); c professional_categories; current_category bigint; verification verification_status;
begin
  perform internal.require_role('DOCTOR');
  select * into c from professional_categories where id=p_category_id;
  if c.id is null then raise exception 'CATEGORY_NOT_FOUND'; end if;
  select verification_status into verification from doctor_profiles where user_id=uid;
  select category_id into current_category from professional_profiles where professional_id=uid;
  if verification = 'APPROVED' and current_category is distinct from p_category_id then
    raise exception 'CATEGORY_CHANGE_REQUIRES_REVIEW';
  end if;
  insert into professional_profiles(professional_id,category_id,scope_of_practice)
    values(uid,p_category_id,nullif(trim(p_specialization),''))
  on conflict (professional_id) do update set category_id=excluded.category_id,
    scope_of_practice=coalesce(excluded.scope_of_practice,professional_profiles.scope_of_practice), updated_at=now();
  if nullif(trim(p_specialization),'') is not null then
    insert into professional_specializations(category_id,name) values(p_category_id,trim(p_specialization)) on conflict do nothing;
  end if;
end $$;

-- Patient silence is never evidence that care occurred. Completion settlement must
-- be performed by an authorized operations/admin action after a real confirmation.
create or replace function internal.can_auto_settle(p_appt bigint)
returns boolean language sql stable security definer set search_path=public as $$
  select false
$$;

create or replace function public.admin_settlement_review_queue()
returns setof appointments language sql security definer set search_path=public as $$
  select a.* from appointments a
  where internal.has_admin_permission('OPERATIONS_REVIEW')
    and a.status='COMPLETED' and a.settled_at is null
    and a.ended_at <= now() - interval '24 hours'
  order by a.ended_at
$$;

revoke all on function public.registration_categories(), public.set_professional_category(bigint,text), public.admin_settlement_review_queue() from public, anon;
grant execute on function public.registration_categories(), public.set_professional_category(bigint,text), public.admin_settlement_review_queue() to authenticated;
