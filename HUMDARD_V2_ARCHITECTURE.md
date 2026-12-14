# Humdard 2.0 Architecture

Date: 2026-12-14

## Current architecture

Humdard is a modular monolith: Flutter patient/professional/admin clients, a Node gateway, PostgreSQL/PostgREST, private storage, and scheduled database jobs. This keeps the pilot affordable while retaining database-owned authorization, appointment transitions and wallet invariants.

## Product boundaries

- Patients request a catalogue service and agree the visit details with an eligible professional.
- Professionals see only qualified, geographically eligible leads and accept transactionally.
- Operations verifies credentials, handles calls, disputes, safety incidents and refunds.
- Humdard does not diagnose, prescribe or replace emergency services.

## Planned bounded modules

1. Identity and roles
2. Service catalogue and credential verification
3. Patient requests and dispatch
4. Appointment lifecycle
5. Wallet, lead fees and reconciliation
6. Notifications and delivery tracking
7. Safety, incidents and support
8. Admin permissions and audit

The existing appointment state machine, wallet ledger, refunds and race-safe lead acceptance remain authoritative. New functionality must be additive migrations and server-side RPCs.

## Release sequence

Phase 0: security/reliability blockers and external provider configuration.

Phase 1: catalogue and category-specific onboarding.

Phase 2: patient/professional UX and dispatch quality.

Phase 3: operations analytics, ratings and controlled growth tooling.

Membership and paid subscriptions remain disabled until pricing, payment, entitlement and refund policies are approved.
