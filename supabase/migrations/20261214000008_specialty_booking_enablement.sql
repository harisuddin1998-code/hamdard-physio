-- Enable the first reviewed specialty catalogue slice and preserve the legacy flow.
update professional_categories set is_enabled = true, updated_at = now()
where slug in ('physiotherapists', 'psychiatrists', 'clinical-psychologists', 'caregivers');

insert into service_catalogue(category_id,name,slug,description,qualifications,visit_duration_minutes,indicative_min_rate,indicative_max_rate,is_enabled,allowed_appointment_types,required_credential_types)
select id,'Psychiatry consultation','psychiatry-consultation','Confidential psychiatric consultation with crisis escalation guidance','Recognised psychiatry specialist registration',45,2500,15000,true,'{ONLINE,HOME_VISIT}','{MEDICAL_LICENSE,SPECIALIST_REGISTRATION}'
from professional_categories where slug='psychiatrists' on conflict (slug) do nothing;
insert into service_catalogue(category_id,name,slug,description,qualifications,visit_duration_minutes,indicative_min_rate,indicative_max_rate,is_enabled,allowed_appointment_types,required_credential_types)
select id,'Clinical psychology consultation','clinical-psychology-consultation','Confidential psychological support and assessment','Recognised clinical psychology qualification',45,2000,12000,true,'{ONLINE,HOME_VISIT}','{PROFESSIONAL_LICENSE,QUALIFICATION}'
from professional_categories where slug='clinical-psychologists' on conflict (slug) do nothing;
insert into service_catalogue(category_id,name,slug,description,qualifications,visit_duration_minutes,indicative_min_rate,indicative_max_rate,is_enabled,allowed_appointment_types,required_credential_types)
select id,'Home caregiver support','home-caregiver-support','Non-clinical support and companionship at home','Identity and safeguarding review',240,1500,12000,true,'{HOURLY_CARE,SHIFT_8_HOURS,SHIFT_12_HOURS}','{IDENTITY,BACKGROUND_CHECK}'
from professional_categories where slug='caregivers' on conflict (slug) do nothing;

-- Keep existing physiotherapists discoverable after the catalogue became service-scoped.
insert into professional_service_offerings(professional_id, service_id)
select pp.professional_id, s.id
from professional_profiles pp
join professional_categories c on c.id = pp.category_id and c.slug = 'physiotherapists'
join service_catalogue s on s.category_id = c.id and s.slug = 'physiotherapy-home-visit'
on conflict do nothing;

-- Specialty booking wrapper that stores the same identity safeguards as the existing patient form.
create or replace function public.create_specialty_post(
  p_patient_name text, p_category_id bigint, p_service_id bigint, p_appointment_type text,
  p_consultation_mode text, p_city_id int, p_area_id int, p_lat numeric, p_lng numeric,
  p_address_note text, p_condition_text text, p_condition_tag text, p_preferred_slot text,
  p_preferred_date date, p_offered_rate int, p_family_member_consent boolean,
  p_emergency_screened boolean, p_gender text, p_cnic_number text, p_cnic_path text,
  p_medical_history text default null)
returns bigint language plpgsql security definer set search_path=public as $$
declare uid uuid := auth.uid(); ph text; ident patient_identity; result_id bigint;
begin
  perform internal.require_role('PATIENT');
  if not p_emergency_screened then raise exception 'EMERGENCY_SCREENING_REQUIRED'; end if;
  select phone into ph from profiles where id=uid;
  select * into ident from patient_identity where user_id=uid;
  if coalesce(p_gender, ident.gender) is null then raise exception 'GENDER_REQUIRED'; end if;
  if coalesce(nullif(regexp_replace(coalesce(p_cnic_number,''),'[^0-9]','','g'),''), ident.cnic_number) is null then raise exception 'CNIC_INVALID'; end if;
  if coalesce(p_cnic_path, ident.cnic_front_path) is null then raise exception 'CNIC_PHOTO_REQUIRED'; end if;
  insert into patient_identity(user_id,gender,cnic_number,cnic_front_path)
  values(uid,coalesce(p_gender,ident.gender),coalesce(nullif(regexp_replace(coalesce(p_cnic_number,''),'[^0-9]','','g'),''),ident.cnic_number),coalesce(p_cnic_path,ident.cnic_front_path))
  on conflict(user_id) do update set gender=excluded.gender,cnic_number=excluded.cnic_number,cnic_front_path=excluded.cnic_front_path,updated_at=now();
  -- The legacy function validates consultation modes against professional profiles;
  -- create the post with its safe legacy default, then persist the selected mode.
  result_id := public.create_specialty_post(p_patient_name,p_category_id,p_service_id,p_appointment_type,'HOME_VISIT',p_city_id,p_area_id,p_lat,p_lng,p_address_note,p_condition_text,p_condition_tag,p_preferred_slot,p_preferred_date,p_offered_rate,p_family_member_consent,p_emergency_screened);
  update patient_posts set patient_gender=coalesce(p_gender,ident.gender), medical_history=nullif(trim(p_medical_history),''), consultation_mode=p_consultation_mode where id=result_id;
  return result_id;
end $$;
