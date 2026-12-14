# Humdard 2.0 Database Plan

## Existing authoritative entities

`profiles`, `doctor_profiles`, `patient_posts`, `appointments`, `wallets`, `wallet_transactions`, `topup_requests`, `disputes`, `doctor_patient_links`, `patient_alerts` and audit/security tables are retained.

## Multi-specialty entities already introduced

`professional_categories`, `service_catalogue`, `professional_profiles`, `professional_specializations`, `professional_service_offerings`, `credential_requirements`, `professional_credentials`, `professional_availability`, `service_pricing`, `category_lead_fees` and `consultation_modes`.

## Next additive entities

- `membership_plans`, `subscriptions`, `subscription_entitlements`
- `professional_reviews` with one-review-per-settled-appointment constraint
- `notification_deliveries` provider status and acknowledgement extension
- `safety_incidents` and escalation events
- normalized `provinces`, `districts`, `tehsils` and locality source metadata

Every migration must be versioned, idempotent, reversible by disable/deprecation first, and tested against the 74-test lifecycle suite. No legacy wallet or appointment rows may be dropped.
