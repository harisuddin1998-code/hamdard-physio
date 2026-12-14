-- Enable MBBS doctors as a distinct general-physician service.
-- This is catalogue enablement only; individual professionals still require
-- reviewer-approved credentials before they can accept leads.
update professional_categories
set is_enabled = true, updated_at = now()
where slug = 'general-physicians';

insert into service_catalogue(
  category_id, name, slug, description, qualifications,
  visit_duration_minutes, indicative_min_rate, indicative_max_rate,
  is_enabled, allowed_appointment_types, required_credential_types
)
select id,
  'MBBS general physician consultation',
  'mbbs-general-physician-consultation',
  'General medical consultation by a verified MBBS doctor',
  'MBBS degree and valid medical registration',
  30, 1500, 20000, true, '{ONLINE,HOME_VISIT}',
  '{MEDICAL_LICENSE,MBBS_CERTIFICATE}'
from professional_categories
where slug = 'general-physicians'
on conflict (slug) do nothing;
