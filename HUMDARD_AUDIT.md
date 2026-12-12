# Hum-Dard Application Audit

Audit date: 12 December 2026  
Scope: repository code, SQL migrations, local gateway, Flutter client, deployment files and existing test suites.  
Method: read-only inspection plus the existing analyzer and SQL lifecycle tests. No application source files were changed for this audit.

## Executive assessment

Hum-Dard is a functional marketplace MVP with a coherent patient, physiotherapist and operations flow. The strongest part is the database-owned appointment and wallet state machine. The existing SQL lifecycle suite passed 74 tests, including lead races, fee holds, refunds, disputes, scheduler behavior and ledger replay.

The application is not ready for an unrestricted public healthcare launch yet. The main blockers are production authentication delivery and abuse controls, the absence of an end-to-end account deletion workflow, manual and placeholder payment operations, incomplete therapist credential verification, lack of push notifications, and unverified production configuration. Membership management, ratings, patient-to-therapist payout and a complete nationwide district catalogue are not implemented.

### Evidence labels

- **Verified** means directly observed in repository code, migrations, tests or command output.
- **Assumption / needs production verification** means the repository cannot prove the behavior of the hosted deployment, external services, real devices or operational policies.

## Verification performed

- `supabase/tests/lifecycle.test.mjs`: **74 passed, 0 failed**.
- `flutter analyze --no-fatal-infos`: no compile errors, **54 informational diagnostics** including Flutter deprecations, const suggestions and two brace-style diagnostics.
- The repository was clean before this report. The only requested artifact created by this audit is this file.
- Hosted Supabase configuration, WhatsApp account state, Play Console state, real devices, payment accounts and retention procedures were not accessible from the repository.

## Implemented feature inventory

| Area | Status | Evidence |
|---|---|---|
| Patient phone login | Implemented with local/custom gateway and Supabase-compatible auth | `app/lib/features/auth/*`, `app/lib/data/session.dart`, `local/gateway.mjs` |
| Patient post creation | Implemented with city, area, GPS fallback, address, condition, rate, date and slot | `app/lib/features/patient/new_post_screen.dart`, `create_post` RPC |
| Patient identity and CNIC | Implemented for gender, CNIC number and private front image | `supabase/migrations/20261209000005_patient_safety.sql` |
| Pakistan location selection | Implemented with cities, areas, GPS matching and geocoding | `app/lib/widgets/pakistan_location_picker.dart`, `location.dart`, location migration |
| Physiotherapist registration | Implemented with CNIC, documents, degree, optional license, service areas, radius and payout details | `app/lib/features/doctor/doctor_register_screen.dart` |
| Therapist verification | Admin approve/reject queue exists | `admin_queues.dart`, `admin_review_doctor` |
| Lead dispatch | City, selected areas, radius, expiry and wallet affordability filters exist | `get_lead_feed`, `internal.doctor_covers` |
| Race-safe lead acceptance | Implemented transactionally with wallet hold | `accept_lead`, unique appointment and ledger indexes |
| Appointment lifecycle | Accepted, call, confirmed, arrived, completed, settled, disputed, refunded and cancelled states exist | `appt_status`, transition functions, appointment screens |
| Patient arrival/completion prompts | In-app realtime alerts and five-minute scheduler exist | `patient_alerts`, `run_scheduled_jobs`, `alert_prompt.dart` |
| Repeat sessions | Implemented without a second lead fee after a settled doctor-patient link | `book_repeat_session`, `doctor_patient_links` |
| Wallet and manual top-ups | Implemented with holds, deductions, refunds and admin approval | wallet tables, RPCs, `wallet_tab.dart`, `topup_screen.dart` |
| Admin operations | Overview, doctor queue, top-up queue, call queue, live sessions, disputes, flags and settings exist | `app/lib/features/admin/*` |
| Backups | Daily server-side backup and manual download UI exists in the custom gateway | `local/backup.mjs`, `admin_settings.dart` |
| Website and policy pages | Public site, privacy, terms and deletion request pages exist | `site/*`, `deploy/web/*` |
| Store bundle | Signed AAB was built locally and store assets are prepared | `app/android/app/build.gradle.kts`, `docs/play/*` |

## Findings

### A. Product scope and incomplete workflows

#### A1. Membership management is absent

- Feature: Membership management
- Current implementation status: **Missing — verified**
- Relevant paths: `app/lib`, `supabase/migrations/20261205000001_schema.sql`, `app/lib/data/repo.dart`
- Identified problem: No membership, plan, entitlement, renewal, expiry, cancellation or membership RPC/table/route exists. The stated product scope includes membership management, but the code implements only patient visits and a physiotherapist wallet.
- Recommended solution: Define membership plans and entitlements first. Add plan, subscription, payment, renewal and cancellation tables with idempotent server functions. Expose the minimum UI only after the financial rules and refund policy are approved.
- Priority: **High**

#### A2. Ratings and reviews are absent

- Feature: Post-visit quality feedback
- Current implementation status: **Missing — verified**
- Relevant paths: `supabase/migrations/20261205000001_schema.sql`, `app/lib/features/patient`, `app/lib/features/doctor`
- Identified problem: There is no rating, review, moderation or therapist quality signal after settlement.
- Recommended solution: Add one review per completed appointment, patient and therapist visibility rules, moderation, abuse reporting and an aggregate score that cannot be used to expose private health details.
- Priority: **Medium**

#### A3. Therapist payout is out of scope

- Feature: Therapist earnings and payout management
- Current implementation status: **Partial — verified**
- Relevant paths: `wallets`, `wallet_transactions`, `topup_requests`, `README.md`
- Identified problem: The wallet charges a lead fee from therapists. Patient visit payment goes directly to the therapist, so the platform has no payout ledger, settlement reconciliation, commission calculation or payout state.
- Recommended solution: Decide whether Hum-Dard is a lead marketplace or a payment intermediary. If the latter, add an escrow/payment provider integration, payout ledger, refunds and reconciliation. If the former, remove ambiguous revenue language and document that Hum-Dard does not collect the patient fee.
- Priority: **High**

#### A4. Dispatch is area matching, not operational dispatch

- Feature: Therapist dispatch
- Current implementation status: **Partial — verified**
- Relevant paths: `supabase/migrations/20261205000002_functions.sql`, `doctor_areas`, `get_lead_feed`, `doctor_shell.dart`
- Identified problem: Matching uses city, selected areas, radius and wallet balance. There is no availability calendar, therapist workload limit, travel-time estimate, round-robin fairness, response SLA, auto-escalation or multi-therapist dispatch policy.
- Recommended solution: Add availability windows, capacity and response timestamps. Define whether the first accept wins, whether operations can assign manually, and what happens when no therapist responds.
- Priority: **High**

#### A5. Patient notification delivery is incomplete

- Feature: Arrival and completion notifications
- Current implementation status: **Partial — verified**
- Relevant paths: `patient_alerts`, `run_scheduled_jobs`, `app/lib/features/patient/alert_prompt.dart`, `README.md`
- Identified problem: Alerts are in-app realtime prompts. A patient who closes the app may not receive the arrival or completion prompt. Auto-settlement after silence can therefore rely on a response the patient never saw.
- Recommended solution: Add FCM push notifications, SMS or a staffed callback fallback. Record delivery and acknowledgement status separately from the business response.
- Priority: **Critical**

#### A6. Location catalogue is not nationwide-complete

- Feature: Pakistan city, district and area coverage
- Current implementation status: **Partial — verified**
- Relevant paths: `supabase/migrations/20261208000004_pakistan_locations.sql`, `README.md`, `app/lib/widgets/pakistan_location_picker.dart`
- Identified problem: The repository documents 136 cities and 3,953 mapped areas, covering 79 major cities. It explicitly does not contain every district, tehsil, village or union council. The picker searches city records and their attached district text, not a normalized nationwide district hierarchy.
- Recommended solution: Add normalized provinces, districts, tehsils and localities with source/version metadata. Support a manual address when no locality is catalogued and monitor unmatched searches.
- Priority: **High**

#### A7. Account deletion is only a request channel

- Feature: Account and medical-data deletion
- Current implementation status: **Partial — verified**
- Relevant paths: `site/delete-account.html`, `app/lib/features/auth/landing_screen.dart`, patient and doctor settings screens, `supabase/migrations/*`
- Identified problem: The app opens a web page that asks the user to call or email support. There is no deletion request table, authenticated self-service deletion RPC, admin queue, identity-verification record, storage cleanup job or completion audit trail.
- Recommended solution: Create a deletion-request workflow with registered-number verification, open-booking handling, retention exceptions, deletion of profile/identity/uploads/alerts and a completion record. Keep login credentials out of support messages.
- Priority: **Critical**

#### A8. Emergency-care and clinical escalation workflow is limited

- Feature: Patient safety escalation
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/features/patient/new_post_screen.dart`, `site/terms.html`, `patient_posts.medical_history`
- Identified problem: A free-text medical history field and a general emergency disclaimer exist. There is no red-flag symptom triage, emergency contact escalation, safeguarding workflow, incident severity model or clinical review process.
- Recommended solution: Add a concise emergency warning and red-flag routing before request submission. Define what operations staff do when a patient reports deterioration, unsafe behavior or a safeguarding concern.
- Priority: **High**

### B. Frontend UI/UX and accessibility

#### B1. Admin experience is substantially better but still operationally dense

- Feature: Admin dashboard
- Current implementation status: **Implemented with UX debt — verified**
- Relevant paths: `app/lib/features/admin/admin_shell.dart`, `admin_queues.dart`, `admin_appt_card.dart`
- Identified problem: The overview now has a queue-first layout, but all seven tabs remain in one horizontally scrollable tab bar. Queue cards load independently and there is no global search, filters, pagination, saved views, bulk actions or visible audit timeline.
- Recommended solution: Add a responsive desktop side navigation, mobile tab fallback, queue filters, search by appointment/phone/status, pagination and a single activity timeline for operations.
- Priority: **Medium**

#### B2. Urdu localisation is inline rather than a full locale system

- Feature: English/Urdu UX
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/core/i18n.dart`, `app/lib/features/*`, `app/lib/core/theme.dart`
- Identified problem: Many labels use inline bilingual tuples. `flutter_localizations` is not used as a complete locale resource system, and the analyzer reports deprecations around Flutter localisation APIs. This makes copy consistency, pluralisation, dates and future translations difficult.
- Recommended solution: Move strings into typed ARB resources, enable proper `en` and `ur` locales, test RTL layouts and add Urdu font/overflow snapshots for every workflow.
- Priority: **Medium**

#### B3. Responsive coverage is partial

- Feature: Mobile, tablet and desktop responsiveness
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/widgets/common.dart`, `app/lib/features/*`, `admin_shell.dart`, `doctor_shell.dart`
- Identified problem: Several screens use `Narrow`, `ListView` and responsive patient cards. Admin and doctor navigation still rely on dense tabs/navigation bars, long forms and dialog-based search. There is no full authenticated tablet/desktop visual regression suite.
- Recommended solution: Define breakpoints and test every signed-in role at phone, tablet and desktop widths. Add keyboard focus order, minimum tap targets, landscape behavior and long-text/large-font cases.
- Priority: **Medium**

#### B4. Accessibility validation is incomplete

- Feature: Accessibility
- Current implementation status: **Partial — verified**
- Relevant paths: all Flutter screens, `e2e/ui-review.mjs`
- Identified problem: Existing UI checks cover selected widths and public flows, but there is no complete semantics audit, screen-reader pass, contrast report, keyboard navigation pass for authenticated screens or reduced-motion review across all animations.
- Recommended solution: Add accessibility acceptance criteria and automated semantics checks for authentication, registration, booking, appointment and admin actions.
- Priority: **Medium**

#### B5. Error and offline states are generic

- Feature: Failure recovery UX
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/widgets/common.dart`, `app/lib/core/errors.dart`
- Identified problem: `AsyncList` provides shared retry and empty states, but there is no offline queue, draft preservation for long registration forms, request idempotency UI or differentiated handling for expired auth, unavailable WhatsApp, timeout and server validation errors.
- Recommended solution: Map stable server error codes to actionable bilingual messages. Preserve drafts locally, disable duplicate submissions and provide a reconnect state.
- Priority: **High**

### C. Backend architecture and API completeness

#### C1. Two backend execution paths increase drift risk

- Feature: Backend architecture
- Current implementation status: **Partial — verified**
- Relevant paths: `supabase/migrations/*`, `local/gateway.mjs`, `local/hum.mjs`, `Dockerfile`, `app/lib/data/repo.dart`
- Identified problem: The project supports hosted Supabase and a custom Node/PostgreSQL/PostgREST-compatible stack. The custom gateway implements local auth, storage, realtime and admin APIs separately. Behavior, security and migrations can drift between the two paths.
- Recommended solution: Choose a production authority. If the custom stack is production, treat it as a supported product with contract tests and security review. If hosted Supabase is production, remove or isolate the custom gateway path and verify every production setting there.
- Priority: **Critical**

#### C2. API contract is implicit and unversioned

- Feature: API completeness
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/data/repo.dart`, `app/lib/data/ops_api.dart`, `supabase/migrations/20261205000002_functions.sql`
- Identified problem: The client depends on RPC names, parameter maps and JSON shapes without an OpenAPI/RPC contract, generated types or version negotiation. A migration changing a JSON field can break a released client.
- Recommended solution: Maintain versioned RPC contracts, generated Dart models or schema validation, migration compatibility tests and deprecation policy.
- Priority: **High**

#### C3. Custom gateway is not a full Supabase security boundary

- Feature: Custom REST, storage and realtime compatibility
- Current implementation status: **Partial — verified**
- Relevant paths: `local/gateway.mjs`, `local/config.mjs`
- Identified problem: The gateway proxies PostgREST, rewrites the public key to a server key, implements storage authorization and filters realtime events in Node. This is a security-sensitive reimplementation with a smaller test surface than Supabase services.
- Recommended solution: Add adversarial tests for JWT claims, path traversal, signed URL expiry, MIME/body limits, realtime subscriptions and authorization for every route. Prefer maintained platform components for production unless this gateway is formally threat-modelled.
- Priority: **Critical**

#### C4. Production observability is insufficiently evidenced

- Feature: Logging, metrics and alerting
- Current implementation status: **Partial — assumption / needs production verification**
- Relevant paths: `local/gateway.mjs`, `local/backup.mjs`, `Dockerfile`
- Identified problem: The code logs OTPs in non-WhatsApp modes, login events, uploads and job errors to stdout. The repository contains no structured log retention, redaction policy, trace IDs, alert thresholds or database performance monitoring.
- Recommended solution: Remove sensitive logs in production, use structured redacted logs, add request IDs and alerts for auth failures, scheduler failures, backup failures, database saturation and 5xx rates.
- Priority: **Critical**

#### C5. No API rate-limit policy is present for all sensitive surfaces

- Feature: Abuse prevention
- Current implementation status: **Partial — verified**
- Relevant paths: `local/gateway.mjs`, `local/config.mjs`
- Identified problem: OTP and password guards exist in the local gateway, but rate limiting is in-process and keyed to local state. The repository does not prove distributed limits, proxy limits, upload throttling, RPC abuse limits or a production WAF policy.
- Recommended solution: Use a shared rate-limit store or edge provider, cap request/body sizes, add per-user and per-IP quotas, and test credential stuffing, OTP enumeration and upload abuse.
- Priority: **High**

### D. Database, privacy and security

#### D1. RLS and SECURITY DEFINER design is a strong foundation

- Feature: Database access control
- Current implementation status: **Implemented — verified**
- Relevant paths: `supabase/migrations/20261205000002_functions.sql`, `20261205000003_rls.sql`, `20261205000004_platform.sql`
- Identified problem: Most writes are revoked from client roles, RLS restricts reads, and state/money mutations are in security-definer RPCs. This is a strength, but the tests do not fully prove hosted role behavior.
- Recommended solution: Preserve this design and add hosted integration tests using real authenticated roles, negative tests for every RPC and security review of every future security-definer function.
- Priority: **High**

#### D2. Medical history is exposed to matching therapists

- Feature: Medical data minimisation
- Current implementation status: **Implemented with privacy risk — verified**
- Relevant paths: `supabase/migrations/20261209000005_patient_safety.sql` (`get_lead_feed`, `appointment_card`)
- Identified problem: `get_lead_feed` returns `medical_history` to every eligible therapist before acceptance. The intent is to give clinical context, but it is sensitive health data and may be visible to multiple therapists who only browse the lead.
- Recommended solution: Collect structured red-flag information separately, minimise the pre-acceptance summary, disclose this sharing clearly and reveal detailed history only to the assigned therapist when operationally necessary.
- Priority: **Critical**

#### D3. CNIC and health-data retention/deletion is not implemented

- Feature: Sensitive data lifecycle
- Current implementation status: **Partial — verified**
- Relevant paths: `patient_identity`, `patient-ids` storage policies, `site/privacy.html`, `site/delete-account.html`
- Identified problem: Private buckets and RLS protect access, but there is no retention period, archival state, deletion cascade for uploads, access audit table or automated purge.
- Recommended solution: Document purpose, retention and legal exceptions. Add an auditable purge job that removes storage objects and identity records after approved deletion, with a restricted retention ledger where required.
- Priority: **Critical**

#### D4. Admin is a single unrestricted operational role

- Feature: Role-based access control
- Current implementation status: **Partial — verified**
- Relevant paths: `user_role` enum, `public.is_admin()`, admin RPCs, `admin_settings.dart`
- Identified problem: All admin users can view CNICs, documents, financial data, disputes, backups and unlock accounts. There are no scoped roles such as verification, finance, support or privacy officer, and no admin action audit log beyond status history for appointments.
- Recommended solution: Introduce least-privilege admin roles, approval separation for refunds/wallet adjustments, immutable admin audit events and access logging for sensitive documents.
- Priority: **High**

#### D5. Sensitive uploads are accepted into memory and not malware-scanned

- Feature: Document upload security
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/data/repo.dart`, `app/lib/widgets/doc_picker.dart`, `local/gateway.mjs`, platform storage migration
- Identified problem: Files up to 5 MB are read into memory and validated largely by extension/content type. There is no antivirus scanning, image metadata stripping, PDF sanitisation, duplicate cleanup or upload retry strategy.
- Recommended solution: Use streaming/object storage upload, validate magic bytes, scan/quarantine files, strip EXIF where appropriate and remove abandoned uploads.
- Priority: **High**

#### D6. Privacy pages are not legal or operational proof

- Feature: Privacy/compliance
- Current implementation status: **Partial — verified / needs external verification**
- Relevant paths: `site/privacy.html`, `site/terms.html`, `site/delete-account.html`, `README.md`
- Identified problem: Pages now explain collection and deletion requests, but they do not prove a completed deletion process, data processor agreements, breach response, consent records or jurisdiction-specific compliance.
- Recommended solution: Have the owner and legal/privacy adviser approve the policy, implement the described controls, record consent/version and publish a support SLA.
- Priority: **High**

### E. Authentication and routing

#### E1. Production authentication depends on a linked WhatsApp session

- Feature: Phone OTP
- Current implementation status: **Partial — verified**
- Relevant paths: `local/config.mjs`, `local/gateway.mjs`, `local/whatsapp.mjs`, `admin_settings.dart`
- Identified problem: In single-port production mode, the default OTP mode is WhatsApp. If the admin unlinks the number or the WhatsApp session expires, new users cannot sign in. Local/demo mode uses fixed `123456` and logs codes.
- Recommended solution: Link a dedicated business number and test reconnect behavior. Add a production SMS/WhatsApp provider fallback, remove OTP logging and alert operations before delivery becomes unavailable.
- Priority: **Critical**

#### E2. Session role lookup fails open to patient UI

- Feature: Role loading and authorization UX
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/data/session.dart`
- Identified problem: If profile or role lookup throws, `AppSession.reload()` catches the error and sets `role = Role.patient`. Server-side checks still protect RPCs, but the client can show the wrong portal and hide an outage or role corruption.
- Recommended solution: Use an explicit `unknown/error` session state, show retry, and force sign-out or a safe blocked screen when role resolution fails.
- Priority: **High**

#### E3. Route parameters are parsed without user-facing validation

- Feature: Deep-link routing
- Current implementation status: **Partial — verified**
- Relevant paths: `app/lib/router.dart`
- Identified problem: Appointment routes call `int.parse` directly. Malformed or stale links can throw during route construction instead of showing a not-found or expired appointment page.
- Recommended solution: Validate IDs, handle parse failure and add ownership-aware not-found states.
- Priority: **Medium**

#### E4. Local credentials and demo OTP are easy to misuse

- Feature: Development/production separation
- Current implementation status: **Present for local development — verified**
- Relevant paths: `README.md`, `local/config.mjs`, `local/sql/90_local_after.sql`, `supabase/config.jsonc`
- Identified problem: Documentation exposes local admin credentials and fixed test OTP. These are acceptable fixtures only when local services are isolated, but dangerous if copied to a public deployment.
- Recommended solution: Keep fixtures in clearly isolated test profiles, refuse fixed OTP and default credentials when `PORT` is set, and fail startup when production secrets or OTP delivery are missing.
- Priority: **Critical**

### F. Therapist verification and patient safety

#### F1. Credential verification is an admin workflow, not external verification

- Feature: Therapist safety verification
- Current implementation status: **Partial — verified**
- Relevant paths: `doctor_profiles`, `register_doctor`, `admin_review_doctor`, `admin_queues.dart`
- Identified problem: The system stores CNIC, degrees and an optional license document. It does not verify a council/license registry, document authenticity, expiry, disciplinary status, identity-to-document match or periodic re-verification.
- Recommended solution: Define mandatory credentials by region, add verification evidence and expiry fields, use a trained reviewer checklist and suspend expired or disputed profiles.
- Priority: **Critical**

#### F2. Patient and therapist safety controls are incomplete

- Feature: Safety incident management
- Current implementation status: **Partial — verified**
- Relevant paths: `ops_flags`, `disputes`, appointment screens, `admin_appt_card.dart`
- Identified problem: Disputes and flags exist for appointment issues, but there is no emergency escalation, safeguarding case type, blocked-user list, repeat-offender workflow, contact masking after cancellation or staff case ownership/SLA.
- Recommended solution: Add incident severity, assigned owner, SLA, evidence, block/suspend actions and a documented escalation path.
- Priority: **High**

### G. Booking, dispatch and appointment lifecycle

#### G1. Core lifecycle is well-defined and tested

- Feature: Booking state machine and ledger integrity
- Current implementation status: **Implemented — verified**
- Relevant paths: `appt_status`, `internal.transition`, `accept_lead`, `settle`, `refund`, `supabase/tests/lifecycle.test.mjs`
- Identified problem: The core state machine is a strength. The remaining risk is operational behavior around missed prompts, manual calls, cancellations and retries.
- Recommended solution: Preserve the transactional functions, add real concurrent load tests, idempotency keys and production metrics for each transition.
- Priority: **High**

#### G2. Appointment scheduling has no calendar conflict enforcement

- Feature: Therapist calendar and double booking
- Current implementation status: **Missing — verified**
- Relevant paths: `appointments`, `submit_appointment_details`, `book_repeat_session`
- Identified problem: The schema stores `scheduled_at` but has no exclusion constraint or availability table preventing overlapping visits for one therapist.
- Recommended solution: Add therapist availability and a database-level overlap constraint, with a timezone policy and travel buffer.
- Priority: **High**

#### G3. Manual operations are a single point of failure

- Feature: Call queue and confirmation
- Current implementation status: **Partial — verified**
- Relevant paths: `admin_confirm_call`, `admin_shell.dart`, `admin_appt_card.dart`
- Identified problem: The lifecycle expects operations staff to call and confirm appointments. There is no SLA timer, backup operator, call outcome taxonomy or automated reminder.
- Recommended solution: Add queue age, assigned operator, call attempts, outcomes, escalation and SLA dashboards.
- Priority: **High**

### H. Payment, membership and revenue

#### H1. Top-ups are manual and use configured destination text

- Feature: Therapist wallet funding
- Current implementation status: **Partial — verified**
- Relevant paths: `topup_requests`, `request_topup`, `app/lib/core/config.dart`, `topup_screen.dart`
- Identified problem: Therapists submit a screenshot, sender account and transaction reference. An admin approves it manually. The app contains a placeholder top-up account default and no automated payment reconciliation.
- Recommended solution: Configure the real destination only through protected deployment configuration. Add duplicate-proof reconciliation, payment webhook support where available, finance permissions and a clear refund/reversal policy.
- Priority: **Critical**

#### H2. Revenue metrics represent lead fees, not full platform revenue

- Feature: Revenue reporting
- Current implementation status: **Partial — verified**
- Relevant paths: `admin_stats`, `wallet_transactions`, `admin_shell.dart`, `README.md`
- Identified problem: Revenue is derived from lead-fee ledger entries. Patient session payments are outside the platform, so “revenue” can be misunderstood as gross booking revenue.
- Recommended solution: Rename metrics to platform lead-fee revenue and add separate gross booking, refunds, outstanding top-ups and reconciliation metrics if payment collection is introduced.
- Priority: **Medium**

### I. Bugs, broken routes and placeholders

#### I1. Build diagnostics need cleanup

- Feature: Code quality and upgrade readiness
- Current implementation status: **Needs cleanup — verified**
- Relevant paths: `app/lib/*`
- Identified problem: Analyzer reports 54 informational diagnostics, primarily `material.dart` deprecations, deprecated form-field `value`, `anonKey`, const suggestions and brace-style issues. These do not currently block compilation but will increase upgrade risk.
- Recommended solution: Resolve deprecations in a planned Flutter upgrade, add a CI analyzer gate for errors and track warnings separately.
- Priority: **Low**

#### I2. Release identity is not reproducible from a clean clone

- Feature: Android release build
- Current implementation status: **Partial — verified**
- Relevant paths: `app/android/app/build.gradle.kts`, ignored `app/android/key.properties`, ignored upload keystore
- Identified problem: The release config expects a local ignored key. A clean CI or teammate checkout cannot reproduce the signed AAB without a secure secret-injection process. The Android namespace also remains `com.example.humdard` while the application ID is `com.originssolutions.humdard`.
- Recommended solution: Store the key in a secure CI secret store, document release steps, verify package identity in Play Console and align namespace if desired without changing the published application ID.
- Priority: **High**

#### I3. Android cleartext traffic is enabled

- Feature: Transport security
- Current implementation status: **Risk — verified**
- Relevant paths: `app/android/app/src/main/AndroidManifest.xml`
- Identified problem: `android:usesCleartextTraffic="true"` permits HTTP connections in the release app. This conflicts with medical and identity data protection unless strictly isolated to a debug build.
- Recommended solution: Set it false for release. Use HTTPS production endpoints and keep local HTTP allowances in a debug manifest or explicit development flavor.
- Priority: **Critical**

#### I4. Deletion and support links are not a backend route

- Feature: Account deletion endpoint
- Current implementation status: **Partial — verified**
- Relevant paths: `site/delete-account.html`, app settings/landing screens
- Identified problem: The page is static and uses email/phone instructions. It does not authenticate a requester or create a server-side ticket.
- Recommended solution: Implement the workflow described in A7 and expose a status reference to the requester.
- Priority: **Critical**

### J. Production deployment and operations

#### J1. The one-container deployment is a concentration of failure

- Feature: Production hosting
- Current implementation status: **Implemented with operational risk — verified**
- Relevant paths: `Dockerfile`, `local/hum.mjs`, `local/config.mjs`
- Identified problem: PostgreSQL, PostgREST, Node gateway, realtime and static app run together. A process, memory, disk or container failure can affect all services. The health check verifies only the gateway HTTP response.
- Recommended solution: Use managed Postgres/storage or separate service monitoring, persistent encrypted volumes, tested restore, resource limits and independent health checks.
- Priority: **High**

#### J2. Backup restore has not been proven

- Feature: Disaster recovery
- Current implementation status: **Partial — assumption / needs production verification**
- Relevant paths: `local/backup.mjs`, `admin_settings.dart`, `Dockerfile`
- Identified problem: The code can create and download backups containing database data and uploaded identity documents. The repository does not show a successful restore drill, offsite encryption, key management or recovery-time objective.
- Recommended solution: Run a staged restore, encrypt backups at rest and in transit, restrict downloads, record retention and define RPO/RTO.
- Priority: **Critical**

#### J3. Hosted configuration is not represented in the repository

- Feature: Production configuration
- Current implementation status: **Unverified — assumption**
- Relevant paths: `local/config.mjs`, `Dockerfile`, `.env` loading, deployment panel outside repository
- Identified problem: The repository cannot prove the hosted `PORT`, `PUBLIC_URL`, JWT secret, WhatsApp mode, admin password, database volume, backup status, proxy headers or TLS configuration.
- Recommended solution: Maintain a redacted production runbook and environment checklist. Verify every item in the hosting panel before public launch.
- Priority: **Critical**

### K. Scalability and performance

#### K1. Area loading caches all areas client-side

- Feature: Location data performance
- Current implementation status: **Implemented with scale risk — verified**
- Relevant paths: `app/lib/data/repo.dart`, `area_picker.dart`, location migration
- Identified problem: `Repo.areas` loads the full `areas` table once, then filters locally. This is acceptable for the current catalogue but scales poorly as districts and localities grow.
- Recommended solution: Filter by `city_id` server-side, paginate search results and add indexed text search.
- Priority: **Medium**

#### K2. Haversine dispatch is database-side per-candidate computation

- Feature: Geo matching
- Current implementation status: **Implemented with scale risk — verified**
- Relevant paths: `internal.haversine_km`, `internal.doctor_covers`, `get_lead_feed`
- Identified problem: Matching computes distance with a SQL function over candidate rows. There is no PostGIS index, bounding-box prefilter or query plan evidence.
- Recommended solution: Add a bounding box and city/area indexes now. Move to PostGIS geography and spatial indexes as coverage and therapist volume grow.
- Priority: **Medium**

#### K3. Lists are mostly fixed-limit client fetches

- Feature: Feed and operations pagination
- Current implementation status: **Partial — verified**
- Relevant paths: `Repo.myPosts`, `patientAppointments`, `doctorAppointments`, admin RPCs, `AsyncList`
- Identified problem: Several lists use fixed limits or fetch a whole queue for the current view. There is no cursor pagination, server-side filtering UI or backpressure for large queues.
- Recommended solution: Add cursor pagination, server-side filters, indexes and queue counts separate from queue rows.
- Priority: **Medium**

#### K4. Realtime and scheduler scaling is unproven

- Feature: Live updates and scheduled jobs
- Current implementation status: **Partial — assumption / needs production verification**
- Relevant paths: `supabase_realtime` publication, `local/gateway.mjs`, `run_scheduled_jobs`
- Identified problem: The custom realtime server keeps in-process socket state and listens to a single PostgreSQL notification connection. The scheduler runs in-process in the custom stack. Multiple replicas would not share sockets or job locks without additional coordination.
- Recommended solution: Use managed realtime/queue infrastructure or add a shared broker, distributed scheduler lock and replica-safe event delivery before horizontal scaling.
- Priority: **High**

## Verified strengths

1. Wallet mutation functions lock rows and append ledger entries. The SQL test replays the ledger to the wallet balance.
2. Lead acceptance is guarded by a conditional state transition and unique appointment index. The test suite verifies a second accept fails.
3. RLS is enabled on application tables, direct client writes are revoked, and sensitive storage buckets are private.
4. Patient and doctor views mask contact information before a lead is accepted.
5. Appointment statuses, history, disputes, flags, refunds and scheduled settlement are represented explicitly.
6. The app has shared loading, retry, empty-state, card, location and bilingual UI components.
7. The existing SQL lifecycle test provides valuable coverage of business rules, although it is not a full hosted security or load test.

## Phased development roadmap

### Phase 0 — Release gate and security closure

1. Confirm the production backend path: hosted Supabase or custom gateway.
2. Link and test the dedicated WhatsApp OTP number, then add a fallback provider.
3. Remove fixed OTPs and OTP logging from production configuration.
4. Disable Android cleartext traffic in release builds.
5. Configure the real payment destination and support channel through protected secrets.
6. Implement deletion requests, storage cleanup, retention rules and admin audit logs.
7. Review health-data minimisation before exposing medical history to multiple therapists.
8. Add production rate limits, error redaction, alerts and a restore drill.

### Phase 1 — Controlled pilot

1. Recruit consenting therapists in Karachi and Lahore.
2. Verify credentials using an approved checklist and record reviewer evidence.
3. Run synthetic and supervised real bookings through every appointment transition.
4. Test missed calls, no response, late arrival, cancellation, dispute, refund and repeat session paths.
5. Confirm payment reconciliation and support response ownership.
6. Test app behavior on real Android phones, weak networks, denied location permission, large text and Urdu RTL.

### Phase 2 — Play Store internal testing

1. Create the Play Console app with `com.originssolutions.humdard`.
2. Upload the signed AAB from `app/build/app/outputs/bundle/release/app-release.aab`.
3. Add store listing, privacy, account deletion and data safety declarations.
4. Invite testers, collect crash/ANR and login evidence, and complete the required testing track.
5. Keep the upload key in secure backup and document CI signing without committing secrets.

### Phase 3 — Product completeness

1. Define and implement membership plans and entitlements.
2. Decide whether the platform collects patient fees or only sells therapist leads.
3. Add payment gateway reconciliation, refunds and payout reporting if the platform collects funds.
4. Add therapist availability, calendar conflict checks, dispatch SLA and capacity controls.
5. Add ratings, reviews, moderation and repeat-offender safety controls.
6. Add FCM/SMS notifications and notification delivery history.

### Phase 4 — Scale and reliability

1. Move location search to server-side pagination and indexed search.
2. Add PostGIS or a spatial index for therapist coverage.
3. Add cursor pagination to feeds and admin queues.
4. Separate database, storage, gateway and realtime responsibilities or use managed services.
5. Add distributed job locks, shared realtime infrastructure, load tests and disaster recovery drills.
6. Establish SLOs for login, lead delivery, call confirmation, settlement, backups and support response.

## Launch decision

**Current decision: suitable for a supervised pilot after Phase 0 security and operations checks. Not suitable for unrestricted public healthcare traffic or real sensitive data until the Critical findings are closed and production evidence is recorded.**

