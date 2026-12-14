# Hum-Dard Credential Verification Test & Operational Readiness Report

Date: 2026-12-14 (Asia/Karachi)

## Decision

**NO-GO for production deployment.** The credential migration and staging smoke suite pass, and the existing 74-test lifecycle suite remains green. Production activation is blocked until a real isolated PostgreSQL/Supabase staging project is exercised with authenticated fixtures, Flutter tooling/builds are run, reviewer evidence flows are verified in the UI, and the owner explicitly approves deployment.

## Verified implementation

- `supabase/migrations/20261216000011_credential_verification_center.sql` provides category requirements, credential statuses, duplicate registration protection, private document policies, immutable credential audit events, eligibility enforcement, and admin review RPCs.
- `supabase/migrations/20261217000012_credential_operational_readiness.sql` makes AHPC registration mandatory for physiotherapists (no grandfather bypass), adds scoped clinical reviewers, reviewer checklist/evidence enforcement, official checklist RPC, expiry reminder queue (30/15/7/1 days), and the scheduled enqueue job.
- `app/lib/features/admin/admin_queues.dart` exposes the Credentials tab and official regulator portal shortcut. Approval remains an admin/reviewer action; registration and verification have no payment path.
- The Verify action now loads the server-defined checklist, requires every item to be explicitly checked, then captures reviewer notes and sends structured evidence to the approval RPC.
- `local/hum.mjs` includes the operational-readiness migration in local rebuilds.

## Tests actually run

1. **Isolated PGlite staging migration smoke:** PASS. Applied schema, patient-safety, specialty, safety, credential and operational-readiness migrations plus seed data. Assertions passed for all requested profession mappings (general physicians, specialist doctors, registered nurses, physiotherapists, psychiatrists, clinical psychologists, caregivers, diagnostic laboratories), reviewer RPCs, checklist RPC, audit/compliance/expiry tables, duplicate-registration index, status constraint, and non-expired VERIFIED booking guard.
2. **Existing SQL lifecycle regression suite:** **74 passed, 0 failed**. Command: `node supabase/tests/lifecycle.test.mjs .`.
3. **Flutter analysis/release build:** NOT RUN — Flutter SDK is not installed/available in the current execution environment (`flutter: NOT_FOUND`).
4. **Live deployment, regulator portals and document-storage integration:** NOT RUN. No production deployment or fabricated regulator result was performed.

## Coverage and remaining blockers

- Category-specific migration coverage is verified; authenticated end-to-end acceptance tests for each category still require a real staging PostgreSQL project with synthetic users, credentials and storage objects.
- Rejection, suspension, expiry, duplicate registration, private-document authorization, reviewer scope and immutable audit behavior are enforced by SQL/RLS but require the authenticated integration test matrix above before release.
- The mandatory checklist backend is present. The admin UI currently has the portal shortcut, but the full interactive checklist/evidence capture needs staging UX verification before enabling approvals.
- Reminder rows are queued by database job; an authorized notification worker/provider and delivery/acknowledgement monitoring must be configured.
- Official regulator verification remains manual until documented, authorized APIs are supplied.
- Existing grandfathered physiotherapist degree evidence does not bypass the new required AHPC credential; those professionals must be re-verified before accepting leads.
- No screenshots were generated in this headless audit run. Capture admin Credentials, rejected/expired restriction, private storage denial and reminder queue screenshots during staging acceptance.

## Host readiness check (2026-12-14)

Flutter, Dart, Android SDK (`adb`/`sdkmanager`), Docker, PostgreSQL (`psql`) and Supabase CLI were all **not found** on the host; `ANDROID_HOME` and `ANDROID_SDK_ROOT` were unset. Installation requires owner approval and network/package-manager access. No installation was attempted.

## Operational release checklist

- [ ] Apply migrations to an isolated staging PostgreSQL/Supabase project and run authenticated synthetic category tests.
- [ ] Configure private credential-document bucket, retention/deletion policy, and verify non-owner/admin access denial.
- [ ] Create clinical reviewer accounts with only their assigned category scopes; verify immutable audit events.
- [ ] Configure reminder worker/provider and delivery acknowledgement tracking.
- [ ] Run `flutter analyze` and signed release builds on a machine with Flutter/Android SDK.
- [ ] Review grandfathered physiotherapists and collect current AHPC evidence.
- [ ] Capture the required staging screenshots and attach them to this report.
- [ ] Owner approval required before any production migration or deployment.
