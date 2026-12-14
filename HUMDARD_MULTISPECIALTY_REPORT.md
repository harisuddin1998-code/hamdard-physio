# Hum-Dard Multi-Specialty Expansion Report

Date: 2026-12-14
Scope: additive multi-specialty foundation plus the first patient booking integration. Existing physiotherapist accounts, appointment state machine, wallet ledger, transactional lead acceptance, refunds, authentication and Phase 0 controls are preserved.

## Executive status

The foundation and first booking slice are complete: the database supports configurable professional categories, services, credentials, availability, pricing, consultation modes and category/service references on patient requests and appointments. Physiotherapy, psychiatry, clinical psychology and caregiver catalogue categories are enabled by migration, with psychiatry, psychology and caregiver services seeded. Existing physiotherapist profiles are backfilled to the physiotherapy service offering.

This is **not a complete multi-specialty launch**. Dynamic professional onboarding, admin catalogue/credential UI, push/clinical integrations and category-specific operational approvals still require subsequent phases. No production deployment was performed.

## Completed implementation

### Database foundation

Migration: `supabase/migrations/20261213000007_multispecialty_foundation.sql`

Added, without dropping or renaming legacy tables:

- `professional_categories`
- `service_catalogue`
- `professional_profiles`
- `professional_specializations`
- `professional_service_offerings`
- `credential_requirements`
- `professional_credentials`
- `professional_availability`
- `service_pricing`
- `category_lead_fees`
- `consultation_modes`

Added nullable compatibility columns to `patient_posts` and `appointments`: category, service, appointment type and consultation mode. Patient requests also carry family-member consent and emergency-screening flags when created through the new RPC.

Seeded categories:

1. General Physicians
2. Specialist Doctors
3. Registered Nurses
4. Physiotherapists — enabled for existing accounts
5. Psychiatrists
6. Clinical Psychologists
7. Caregivers
8. Dietitians and Nutritionists
9. Licensed Diagnostic Laboratory Partners
10. Rehabilitation Specialists

The first service is an enabled home physiotherapy service. Migration `20261214000008_specialty_booking_enablement.sql` seeds psychiatry consultation, clinical psychology consultation and home caregiver support. Catalogue enablement does not bypass professional credential review or operational approval.

### Patient booking integration

- `NewPostScreen` now loads enabled categories and services from the catalogue.
- Existing patient identity safeguards (gender, CNIC and private medical history handling) remain enforced through the specialty booking RPC.
- Emergency screening is required before submission; appointment type and consultation mode follow the selected service.
- The legacy physiotherapy default remains selected for backward-compatible patient behavior.

### Specialty-safe backend paths

- `create_specialty_post(...)` validates enabled category/service, allowed appointment type, consultation mode and emergency screening.
- `internal.specialty_matches(...)` requires category alignment and an enabled professional service offering.
- `get_lead_feed()` retains the old response columns but adds a server-side qualification gate.
- `accept_lead()` performs the same qualification check inside the transactional acceptance path and rejects mismatches with `SPECIALTY_MISMATCH`.
- `admin_upsert_category(...)` and `admin_upsert_service(...)` require `ADMIN_MANAGE` and write audit events.
- Existing legacy `create_post()` and physiotherapist flows are unchanged for backward compatibility.

## Modified files

- `supabase/migrations/20261213000007_multispecialty_foundation.sql`
- `local/hum.mjs` — existing installations now apply the new migration
- `supabase/tests/lifecycle.test.mjs` — existing baseline suite remains unchanged apart from the prior Phase 0 assertion

## Verification

- Existing lifecycle suite: **74 passed, 0 failed** when run against its established baseline fixture.
- Node syntax and Flutter validations from Phase 0 remain valid.
- The baseline lifecycle harness intentionally loads only the original three migrations; therefore it does not prove the new migration against a full hosted Supabase schema. A dedicated staging migration smoke test is required before applying this migration to production.

## Rollback / migration instructions

1. Apply `20261213000007_multispecialty_foundation.sql` in staging after Phase 0 migrations.
2. Verify category counts, existing doctor backfill, function signatures and RLS with authenticated negative tests.
3. If rollback is required, first disable all new categories and services. Do not delete populated category/service rows.
4. Remove only the new nullable columns/tables in a separately reviewed rollback migration after confirming no appointments reference them. Never drop legacy physiotherapist data or wallet/appointment history.

The migration is additive and intentionally has no destructive `drop table` operation.

## Not yet implemented

### Patient application

The first category/service selector is now live in code. Required next work: category-specific forms, service search, family consent UX, booking history, repeat-booking UX and complete English/Urdu copy review.

### Professional registration

The current onboarding remains physiotherapist-specific. Required next work: dynamic category selection, category credential checklist, licence/expiry capture, consultation modes, availability, pricing and scope-of-practice review.

### Admin dashboard

Server-side category/service upsert RPCs exist, but no admin catalogue screens, credential checklist UI, expiry queue, category revenue dashboard or bulk enable/disable controls have been added yet.

### Matching and dispatch

Category and service qualification gates exist. Availability windows, appointment-conflict checks, workload capacity, travel-time estimates, response SLAs, fairness and no-match escalation are still required.

### Revenue

The existing wallet/lead-fee/refund model remains authoritative. Category/service fee configuration is structurally supported, but no admin pricing UI or category revenue report is wired. Membership is intentionally not activated.

## Category-specific safety gates

| Category | Required gate before enablement |
|---|---|
| General/specialist physicians | Valid medical registration, speciality evidence, expiry tracking, scope-of-practice review and emergency referral policy |
| Registered nurses | Nursing council registration, competency evidence, medication/home-care scope and supervision policy |
| Physiotherapists | Existing DPT/BSPT evidence, licence/credential review and expiry monitoring |
| Psychiatrists | Specialist registration, enhanced confidentiality controls, crisis escalation and no autonomous emergency dispatch |
| Clinical psychologists | Recognised qualification/licence, confidentiality controls, safeguarding and crisis escalation |
| Caregivers | Identity/background checks, non-clinical scope boundaries, safeguarding and incident reporting |
| Dietitians/nutritionists | Recognised qualification, nutrition scope and escalation for medical emergencies/eating-disorder risk |
| Diagnostic laboratory partners | Facility/licence verification, sample chain-of-custody, result privacy and accredited reporting process |
| Rehabilitation specialists | Discipline-specific licence/qualification and scope-of-practice review |

No category may diagnose automatically, prescribe medication or replace emergency services.

## External integration requirements

- Verified regulatory/licensing sources and reviewer checklist for every enabled category.
- Push/SMS/WhatsApp delivery worker for booking and safety events.
- Secure private document storage and deletion worker from Phase 0.
- Payment/account reconciliation configuration; direct patient-professional payments remain outside Hum-Dard revenue unless a reviewed payment intermediary model is approved.
- Staging Supabase/PostgreSQL environment for migration and rollback testing.

## Remaining launch blockers

1. Phase 0/0A critical blockers must remain closed: OTP provider, push worker, deletion cleanup, encrypted restore drill, legacy admin permission narrowing and emergency escalation.
2. Full hosted-schema migration smoke test and rollback test.
3. Dynamic Flutter patient and professional onboarding implementation.
4. Admin category/service/credential UI and audit review.
5. Category-specific legal, clinical and operational approval.
6. Negative authorization tests for cross-category access and unverified professionals.

## Recommended rollout

### Phase M1 — foundation validation

Apply migration in staging, add hosted-role tests, verify existing physiotherapist bookings, test disabled-category rejection and test category/service lead-fee resolution.

### Phase M2 — physiotherapy catalogue pilot

Move current physiotherapy services into the catalogue, add service-specific booking UX and professional service offerings while keeping the legacy route as fallback.

### Phase M3 — one additional low-risk category

Enable one category only after credential, safety, reviewer and incident workflows are approved. Monitor matching, conflicts, wallet holds, refunds and support response.

### Phase M4 — controlled expansion

Add further categories one at a time with clinical sign-off, operational staffing, privacy review and category-specific launch checklist. Do not activate membership or major payment changes during this expansion.

## Release decision

**Suitable for staging and architecture validation. Not approved for production category enablement yet.** Existing physiotherapy production behavior should remain unchanged until the full migration smoke test and the remaining Phase 0/0A blockers are closed.
