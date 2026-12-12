# Hum-Dard Phase 0 Production Security Hardening Report

Date: 2026-12-12  
Scope: read-only audit follow-up and additive Phase 0 hardening. No production deployment was performed.

## Executive result

The existing appointment state machine, wallet ledger, race-safe lead acceptance, refund paths and UI were preserved. The 74-test SQL lifecycle suite passes after the migration and the new lead-feed regression assertion. Flutter analysis has no errors or warnings; the remaining 54 diagnostics are informational/pre-existing framework and style notices. The Flutter release web build completed successfully.

This is **not yet a production release approval**. External WhatsApp/OTP, push provider, payment-account, backup-key and storage-cleanup credentials are not present in this repository, and several controls are interfaces/fail-closed guards rather than live integrations.

## Implemented, verified changes

| Area | Status | Files | Priority |
|---|---|---|---|
| Authoritative backend/config drift | Added production config validation: HTTPS `PUBLIC_URL`, explicit admin email, WhatsApp OTP mode, fallback-secret pairing, encrypted-backup key requirement. Existing DB upgrades now apply the Phase 0 migration. | `local/config.mjs`, `local/hum.mjs` | Critical |
| OTP safety | Production fixed OTP/default local credentials are rejected. OTP values are no longer logged in single-port mode. WhatsApp delivery failure uses an authenticated HTTPS fallback interface and fails closed when unavailable. | `local/gateway.mjs`, `local/otp_delivery.mjs` | Critical |
| Android transport | Cleartext traffic removed from the main manifest; isolated debug manifest retains cleartext for local development. | `app/android/app/src/main/AndroidManifest.xml`, `app/android/app/src/debug/AndroidManifest.xml` | High |
| Pre-acceptance privacy | New `get_lead_feed()` return shape omits `medical_history`. Appointment cards expose medical history only to admin, the assigned therapist or the patient. | `supabase/migrations/20261212000006_phase0_security.sql` | Critical |
| Account deletion | Authenticated deletion-request RPC, unique open-request protection, admin queue/process RPC, identity anonymisation, retention reason and storage-cleanup work queue added. Patient/therapist menus now submit an authenticated request instead of only opening a static page. | migration, `app/lib/data/repo.dart`, patient/doctor screens | High |
| Admin audit and permissions | Permission catalogue, permission grant RPC and immutable admin audit events added. Sensitive private-file viewing is audited in the client. New privacy, credential and safety RPCs enforce scoped permissions. | migration, `app/lib/features/admin/admin_queues.dart`, `app/lib/data/repo.dart` | High |
| Push delivery | Device registration, delivery rows, acknowledgement RPC and alert enqueue trigger added. Scheduler no longer auto-settles when a completion notification exists but is not delivered/acknowledged. Existing no-device in-app behaviour remains backward compatible. | migration | High |
| Therapist verification | Credential review evidence, notes, reviewer, expiry and review-due fields added; invalid decisions are rejected and non-terminal decisions do not corrupt the existing verification enum. | migration | High |
| Top-up reconciliation | Normalized transaction reference and unique index/trigger prevent whitespace/case duplicate references. Placeholder top-up account defaults removed from Flutter configuration. | migration, `app/lib/core/config.dart` | High |
| Safety incidents | Emergency/safeguarding incident table, ownership check, severity/category/status and admin safety queue RPC added. | migration | High |
| Backups | Production backups require `HUMDARD_BACKUP_KEY`; AES-256-GCM encrypted archive output (`.tar.gz.enc`) is supported, with local unencrypted mode retained for development. | `local/backup.mjs`, `local/config.mjs` | Critical |

## Tests and validation

- SQL lifecycle regression: **74 passed, 0 failed** (`supabase/tests/lifecycle.test.mjs`). Added assertion that lead feeds do not contain `medical_history`.
- Flutter analyzer: no `error` or `warning` diagnostics; 54 informational diagnostics remain (deprecated Material API, const/style notices already present).
- Flutter release web build: **passed** with `flutter build web --release --no-pub --base-href /app/`.
- No production deploy, hosting fetch, Play upload, WhatsApp scan or external provider call was performed.

## Modified files

- `supabase/migrations/20261212000006_phase0_security.sql`
- `supabase/tests/lifecycle.test.mjs`
- `local/config.mjs`
- `local/hum.mjs`
- `local/gateway.mjs`
- `local/otp_delivery.mjs`
- `local/backup.mjs`
- `app/android/app/src/main/AndroidManifest.xml`
- `app/android/app/src/debug/AndroidManifest.xml`
- `app/lib/data/repo.dart`
- `app/lib/core/config.dart`
- `app/lib/features/admin/admin_queues.dart`
- `app/lib/features/patient/patient_home.dart`
- `app/lib/features/doctor/doctor_settings_screen.dart`
- `app/lib/features/doctor/doctor_status_screen.dart`

## Verified findings still requiring follow-up

1. **External delivery integrations are not configured (Critical).** `HUMDARD_OTP=whatsapp`, WhatsApp provider credentials, OTP fallback URL/secret, and FCM/APNs/WebPush worker credentials must be provisioned and tested. The code deliberately does not simulate delivery.
2. **Storage deletion worker is not live (High).** Approval creates `deletion_storage_cleanup` rows; a privileged worker must delete only eligible objects, mark `DELETED/RETAINED/FAILED`, and complete the auth-user deletion through the hosting provider’s server-side admin API. No service-role secret is stored in source.
3. **Existing legacy admin RPCs still use the broad `ADMIN` gate (High).** New sensitive Phase 0 RPCs are permission-scoped, but the older doctor/top-up/settlement/dispute RPC family requires a subsequent compatibility migration to map each operation to `VERIFICATION_REVIEW`, `FINANCE_REVIEW`, `OPERATIONS_REVIEW` or `SAFETY_REVIEW`.
4. **Push provider worker is not implemented (High).** Database delivery/ack tracking is present, but an out-of-process worker must claim pending rows, call the provider, persist provider IDs/status/errors, and retry with backoff.
5. **Emergency workflow UI/escalation (High).** The database incident path exists; production requires patient/therapist red-flag screening copy, visible emergency contact guidance, an operations escalation/on-call process and response-time monitoring.
6. **Backup restore evidence (Critical).** Encrypted backup creation exists, but a documented restore drill against an isolated PostgreSQL/storage instance is still required. Keep the key in a managed secret store; never commit it.
7. **Payment provider/account configuration (High).** Manual top-ups remain an operations workflow. Configure the real receiving account and reconciliation review process before accepting money.

## External configuration required

Production must provide: `PUBLIC_URL` (HTTPS), `ADMIN_EMAIL`, `ADMIN_PASSWORD`/managed admin provisioning, `HUMDARD_OTP=whatsapp`, WhatsApp credentials, optional `HUMDARD_OTP_FALLBACK_URL` + `HUMDARD_OTP_FALLBACK_SECRET`, `HUMDARD_BACKUP_KEY` (32-byte base64), push provider credentials, payment receiving account, encrypted object-storage backup destination, and a server-side service-role mechanism for deletion cleanup. Values must be injected by the hosting secret manager, not committed to GitHub.

## Phased roadmap

### Phase 0A — release gate (before pilot)

Run the release web/APK builds, apply the migration in a staging clone, configure secrets, execute OTP/push/payment negative tests, verify no medical history in lead responses, and complete an encrypted backup restore drill. Review and narrow legacy admin RPC permissions.

### Phase 0B — controlled pilot

Deploy only to staging/pilot, register real push devices, exercise delivery/ack and failed-provider paths, process a deletion request end-to-end, review credential expiry alerts, and monitor ledger/settlement invariants. No automatic production deployment.

### Phase 1 — reliability completion

Implement push worker with retries, storage/auth deletion worker, emergency escalation/on-call tooling, provider webhook verification, and scheduled restore tests. Add negative authorization and integration test coverage for every admin permission and sensitive-data route.

### Phase 2 — product expansion

Only after Phase 0 sign-off: membership, richer payment automation, therapist payouts/ratings, complete district catalogue verification, analytics and UI redesign work.

## Production release checklist

- [ ] Staging migration applied and rollback tested.
- [ ] All required secrets supplied by a secret manager; no secrets in Git history.
- [ ] WhatsApp OTP and fallback delivery tested; fixed OTP rejected in production.
- [ ] FCM/APNs/WebPush worker and acknowledgement monitoring live.
- [ ] Legacy admin RPC permissions narrowed and audit events reviewed.
- [ ] Deletion request → approval → storage cleanup → auth deletion tested.
- [ ] Credential evidence and expiry review process assigned to named staff.
- [ ] Real payment receiving account and duplicate reconciliation tested.
- [ ] Emergency incident escalation/on-call drill completed.
- [ ] Encrypted backup downloaded off-host and isolated restore verified.
- [ ] 74 SQL tests pass; Flutter analyzer has no errors; release build exits 0.
- [ ] Manual security/privacy review complete; only then approve pilot deployment.
