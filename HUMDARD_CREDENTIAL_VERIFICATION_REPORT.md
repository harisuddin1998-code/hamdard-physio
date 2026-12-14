# Humdard Credential Verification Report

Date: 2026-12-14

## Implemented

- Additive migration `supabase/migrations/20261216000011_credential_verification_center.sql`.
- Category-specific credential requirements for PMDC, PNMC, AHPC, postgraduate specializations, psychology training, caregiver checks and laboratory licensing.
- Private credential evidence fields: registration number, authority, university, qualification, issue/expiry dates, official portal URL and reviewer notes.
- Status model: `PENDING`, `UNDER_REVIEW`, `ADDITIONAL_DOCUMENTS_REQUIRED`, `VERIFIED`, `REJECTED`, `EXPIRED`, `SUSPENDED`.
- Duplicate registration detection by issuing authority and registration number.
- Immutable `credential_audit_events` and regulatory compliance records.
- Secure credential submission RPC with ownership/path validation and no registration fee.
- Permission-scoped admin queue/review RPCs and a new Flutter Admin “Credentials” tab.
- Booking eligibility now requires approved professional status, matching category, enabled service offering and required non-expired verified credentials. Existing approved physiotherapist degree evidence is carried forward; no new professional is auto-approved.
- Public verified badge exposes only display name, category and a generic verified label.
- Expiry queue RPC for credentials due within 30 days.

## Tests actually run

- Existing baseline SQL lifecycle suite before this migration: **74 passed, 0 failed**.
- Website JavaScript syntax checks passed for the current website assets.
- The new hosted-schema migration has not yet been applied to production or a full staging PostgreSQL clone in this shell; therefore no fabricated end-to-end credential approval result is claimed.

## Regulatory requirements still outstanding

1. Confirm PMDC, PNMC, AHPC and provincial laboratory portal procedures with authorized clinical/compliance staff.
2. Obtain documented regulator API access before implementing any API integration; current design is manual portal verification.
3. Define caregiver background-check vendor/process, reference retention and provincial scope.
4. Assign named clinical reviewers and evidence standards per category.
5. Configure expiry reminders/notifications and storage cleanup workers in production.
6. Apply migration in staging, run negative authorization tests, concurrent matching tests and synthetic category approvals.

No credential is approved by OCR or by a frontend flag. Paid registration remains disabled; professional verification remains free.
