# ہم-Dard (Hum-Dard) — MVP Design: Data Model, State Machine & API

On-demand home-physiotherapy lead marketplace. Patients post a need + budget; verified
physiotherapists in range accept the lead; the platform charges a **one-time lead fee**
(held from a prepaid wallet) for the first session of each new doctor–patient pair.

Money is stored as **integer PKR** (no paisa). All timestamps are UTC (`timestamptz`), rendered in PKT.

---

## 1. Lead-fee slabs

```
fee(rate) =  350   if rate <= 1500
             600   if 1501 <= rate <= 2500
             1000  if rate >= 2501
```

- The fee is computed from the patient's **offered rate** when the post is created and stored on the post
  (`patient_posts.lead_fee`). Wallet eligibility and the hold use this value.
- If the doctor's **agreed rate** in the Appointment Form falls into a different slab, the fee is **not**
  recomputed (MVP rule; this stops doctors from under-reporting the agreed rate). The ops call verifies the agreed rate anyway.
- **Repeat sessions are free:** if a `doctor_patient_links` row already exists for (doctor, patient), the fee is 0,
  both for follow-up sessions the doctor books and for any new post by that patient that the same doctor accepts.

---

## 2. Relational schema (PostgreSQL)

```sql
-- ───────────── Identity ─────────────
CREATE TYPE user_role AS ENUM ('PATIENT','DOCTOR','ADMIN');

CREATE TABLE users (
  id               BIGSERIAL PRIMARY KEY,
  role             user_role NOT NULL,
  phone            VARCHAR(15) NOT NULL UNIQUE,      -- E.164, e.g. +923001234567
  phone_verified_at TIMESTAMPTZ,
  full_name        VARCHAR(120),
  email            VARCHAR(160) UNIQUE,              -- doctors/admins optional
  password_hash    TEXT,                             -- NULL for OTP-only patients
  is_active        BOOLEAN NOT NULL DEFAULT TRUE,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE otp_codes (
  id          BIGSERIAL PRIMARY KEY,
  phone       VARCHAR(15) NOT NULL,
  code_hash   TEXT NOT NULL,                         -- never store plaintext OTP
  purpose     VARCHAR(20) NOT NULL DEFAULT 'LOGIN',
  attempts    SMALLINT NOT NULL DEFAULT 0,           -- lock after 5
  expires_at  TIMESTAMPTZ NOT NULL,                  -- now() + 5 min
  consumed_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON otp_codes (phone, created_at DESC);

-- ───────────── Geography ─────────────
CREATE TABLE cities (
  id   SERIAL PRIMARY KEY,
  name VARCHAR(60) NOT NULL UNIQUE                   -- Lahore, Karachi, Islamabad…
);

CREATE TABLE areas (
  id      SERIAL PRIMARY KEY,
  city_id INT NOT NULL REFERENCES cities(id),
  name    VARCHAR(80) NOT NULL,                      -- DHA Phase 5, Gulberg III…
  lat     NUMERIC(9,6) NOT NULL,                     -- area centroid
  lng     NUMERIC(9,6) NOT NULL,
  UNIQUE (city_id, name)
);

-- ───────────── Doctors ─────────────
CREATE TYPE verification_status AS ENUM ('PENDING','APPROVED','REJECTED');
CREATE TYPE payout_method AS ENUM ('EASYPAISA','JAZZCASH');

CREATE TABLE doctor_profiles (
  user_id              BIGINT PRIMARY KEY REFERENCES users(id),
  cnic_number          CHAR(15) NOT NULL UNIQUE,     -- 35202-1234567-1
  cnic_front_url       TEXT NOT NULL,
  cnic_back_url        TEXT NOT NULL,
  degree_title         VARCHAR(60) NOT NULL,         -- DPT, BSPT, MSPT…
  degree_doc_url       TEXT NOT NULL,
  license_number       VARCHAR(40),
  license_doc_url      TEXT,
  experience_years     SMALLINT NOT NULL CHECK (experience_years >= 0),
  gender               VARCHAR(10),                  -- patients may ask for a same-gender therapist
  city_id              INT NOT NULL REFERENCES cities(id),
  base_lat             NUMERIC(9,6),                 -- origin for radius matching
  base_lng             NUMERIC(9,6),
  travel_radius_km     SMALLINT NOT NULL DEFAULT 5 CHECK (travel_radius_km BETWEEN 1 AND 50),
  payout_method        payout_method NOT NULL,
  payout_account_no    VARCHAR(20) NOT NULL,
  payout_account_title VARCHAR(120) NOT NULL,
  verification_status  verification_status NOT NULL DEFAULT 'PENDING',
  rejection_reason     TEXT,
  verified_by          BIGINT REFERENCES users(id),
  verified_at          TIMESTAMPTZ,
  is_accepting_leads   BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE doctor_areas (
  doctor_id BIGINT REFERENCES doctor_profiles(user_id) ON DELETE CASCADE,
  area_id   INT    REFERENCES areas(id),
  PRIMARY KEY (doctor_id, area_id)
);

-- ───────────── Wallet ─────────────
CREATE TABLE wallets (
  id                BIGSERIAL PRIMARY KEY,
  doctor_id         BIGINT NOT NULL UNIQUE REFERENCES doctor_profiles(user_id),
  available_balance INT NOT NULL DEFAULT 0 CHECK (available_balance >= 0),
  held_balance      INT NOT NULL DEFAULT 0 CHECK (held_balance >= 0),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- "Current balance" shown to doctor = available + held; "Spendable" = available.

CREATE TYPE wallet_txn_type AS ENUM (
  'TOPUP',        -- +available         (admin-approved top-up)
  'HOLD',         -- -available +held   (lead accepted)
  'DEDUCT',       -- -held              (session settled → platform revenue)
  'REFUND',       -- -held +available   (fake lead / no-show / dispute in doctor's favour)
  'ADJUSTMENT'    -- ±available         (manual admin correction, note required)
);

CREATE TABLE wallet_transactions (                   -- append-only ledger
  id               BIGSERIAL PRIMARY KEY,
  wallet_id        BIGINT NOT NULL REFERENCES wallets(id),
  type             wallet_txn_type NOT NULL,
  amount           INT NOT NULL CHECK (amount > 0),  -- ADJUSTMENT sign via direction column
  direction        SMALLINT NOT NULL DEFAULT 1 CHECK (direction IN (-1, 1)),
  available_after  INT NOT NULL,
  held_after       INT NOT NULL,
  appointment_id   BIGINT,                           -- FK added below
  topup_request_id BIGINT,
  created_by       BIGINT REFERENCES users(id),      -- NULL = system
  note             TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON wallet_transactions (wallet_id, created_at DESC);
-- Idempotency: one HOLD and at most one DEDUCT/REFUND per appointment
CREATE UNIQUE INDEX uq_txn_hold   ON wallet_transactions (appointment_id) WHERE type = 'HOLD';
CREATE UNIQUE INDEX uq_txn_close  ON wallet_transactions (appointment_id) WHERE type IN ('DEDUCT','REFUND');

CREATE TYPE request_status AS ENUM ('PENDING','APPROVED','REJECTED');

CREATE TABLE topup_requests (
  id             BIGSERIAL PRIMARY KEY,
  doctor_id      BIGINT NOT NULL REFERENCES doctor_profiles(user_id),
  amount         INT NOT NULL CHECK (amount >= 500),
  method         payout_method NOT NULL,
  sender_account VARCHAR(20),
  txn_reference  VARCHAR(40) NOT NULL UNIQUE,         -- Easypaisa/JazzCash TID; stops the same TID being submitted twice
  screenshot_url TEXT NOT NULL,
  status         request_status NOT NULL DEFAULT 'PENDING',
  reviewed_by    BIGINT REFERENCES users(id),
  reviewed_at    TIMESTAMPTZ,
  reject_reason  TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ───────────── Leads & Appointments ─────────────
CREATE TYPE post_status AS ENUM ('POSTED','ACCEPTED','EXPIRED','CANCELLED');

CREATE TABLE patient_posts (
  id                BIGSERIAL PRIMARY KEY,
  patient_id        BIGINT NOT NULL REFERENCES users(id),
  patient_name      VARCHAR(120) NOT NULL,
  contact_phone     VARCHAR(15) NOT NULL,            -- hidden from doctors until accepted
  city_id           INT NOT NULL REFERENCES cities(id),
  area_id           INT REFERENCES areas(id),
  lat               NUMERIC(9,6),
  lng               NUMERIC(9,6),
  address_note      TEXT,                            -- hidden until accepted
  condition_text    TEXT NOT NULL,                   -- "Lower back pain after surgery"
  condition_tag     VARCHAR(40),                     -- BACK_PAIN, KNEE, STROKE_REHAB, SPORTS, OTHER
  preferred_slot    VARCHAR(20) NOT NULL,            -- MORNING / AFTERNOON / EVENING / specific
  preferred_date    DATE,
  offered_rate      INT NOT NULL CHECK (offered_rate >= 500),
  lead_fee          INT NOT NULL,                    -- slab fee frozen at post time
  status            post_status NOT NULL DEFAULT 'POSTED',
  accepted_by       BIGINT REFERENCES doctor_profiles(user_id),
  accepted_at       TIMESTAMPTZ,
  expires_at        TIMESTAMPTZ NOT NULL,            -- e.g. created_at + 48h
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (area_id IS NOT NULL OR (lat IS NOT NULL AND lng IS NOT NULL))
);
CREATE INDEX ON patient_posts (city_id, status, created_at DESC);

CREATE TYPE appt_status AS ENUM (
  'ACCEPTED',        -- lead taken, fee on HOLD, awaiting doctor's appointment form
  'PENDING_CALL',    -- appointment form submitted, in ops call queue
  'CALL_CONFIRMED',  -- ops verified with patient
  'ARRIVED',         -- patient tapped "Yes" on arrival alert
  'COMPLETED',       -- doctor tapped "Session End"; awaiting patient confirmation
  'SETTLED',         -- patient confirmed (or admin settled) → fee DEDUCTED
  'DISPUTED',        -- patient reported issue → admin queue
  'REFUNDED',        -- admin refunded hold (fake / no-show / dispute upheld)
  'CANCELLED'        -- cancelled before visit (handled with a refund when a hold exists)
);

CREATE TABLE appointments (
  id                BIGSERIAL PRIMARY KEY,
  post_id           BIGINT REFERENCES patient_posts(id),   -- NULL for repeat sessions
  patient_id        BIGINT NOT NULL REFERENCES users(id),
  doctor_id         BIGINT NOT NULL REFERENCES doctor_profiles(user_id),
  session_number    INT NOT NULL DEFAULT 1,                -- per doctor–patient pair
  is_lead_session   BOOLEAN NOT NULL,                      -- TRUE only for the fee-bearing first visit
  lead_fee          INT NOT NULL DEFAULT 0,                -- 0 for repeats
  scheduled_at      TIMESTAMPTZ,                           -- from appointment form
  agreed_rate       INT,
  doctor_notes      TEXT,
  status            appt_status NOT NULL DEFAULT 'ACCEPTED',
  details_submitted_at TIMESTAMPTZ,
  call_confirmed_by BIGINT REFERENCES users(id),
  call_confirmed_at TIMESTAMPTZ,
  arrived_at        TIMESTAMPTZ,
  ended_at          TIMESTAMPTZ,
  settled_at        TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (post_id)                                         -- one appointment per lead
);
CREATE INDEX ON appointments (status, scheduled_at);
CREATE INDEX ON appointments (doctor_id, status);
CREATE INDEX ON appointments (patient_id, status);

ALTER TABLE wallet_transactions
  ADD FOREIGN KEY (appointment_id) REFERENCES appointments(id),
  ADD FOREIGN KEY (topup_request_id) REFERENCES topup_requests(id);

-- Ensures the lead fee is charged once per doctor–patient pair
CREATE TABLE doctor_patient_links (
  doctor_id            BIGINT REFERENCES doctor_profiles(user_id),
  patient_id           BIGINT REFERENCES users(id),
  first_appointment_id BIGINT NOT NULL REFERENCES appointments(id),
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (doctor_id, patient_id)
);

CREATE TABLE appointment_status_history (            -- audit trail for every transition
  id             BIGSERIAL PRIMARY KEY,
  appointment_id BIGINT NOT NULL REFERENCES appointments(id),
  from_status    appt_status,
  to_status      appt_status NOT NULL,
  actor_id       BIGINT REFERENCES users(id),          -- NULL = system/scheduler
  note           TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ───────────── Alerts, Ops flags, Disputes ─────────────
CREATE TYPE alert_type     AS ENUM ('ARRIVAL_CHECK','COMPLETION_CHECK');
CREATE TYPE alert_response AS ENUM ('YES','NOT_YET','REPORT_ISSUE');

CREATE TABLE patient_alerts (
  id             BIGSERIAL PRIMARY KEY,
  appointment_id BIGINT NOT NULL REFERENCES appointments(id),
  patient_id     BIGINT NOT NULL REFERENCES users(id),
  type           alert_type NOT NULL,
  channel        VARCHAR(10) NOT NULL DEFAULT 'IN_APP',   -- IN_APP / SMS / WHATSAPP
  sent_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  response       alert_response,
  responded_at   TIMESTAMPTZ,
  reminder_count SMALLINT NOT NULL DEFAULT 0
);
CREATE INDEX ON patient_alerts (patient_id) WHERE response IS NULL;

CREATE TYPE flag_type AS ENUM ('ARRIVAL_NOT_YET','ARRIVAL_NO_RESPONSE','COMPLETION_NO_RESPONSE','OTHER');

CREATE TABLE ops_flags (
  id             BIGSERIAL PRIMARY KEY,
  appointment_id BIGINT NOT NULL REFERENCES appointments(id),
  type           flag_type NOT NULL,
  is_open        BOOLEAN NOT NULL DEFAULT TRUE,
  resolved_by    BIGINT REFERENCES users(id),
  resolution_note TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at    TIMESTAMPTZ
);

CREATE TYPE dispute_reason     AS ENUM ('NO_SHOW','LATE','INCOMPLETE_SESSION','RATE_MISMATCH','BEHAVIOUR','FAKE_LEAD','OTHER');
CREATE TYPE dispute_resolution AS ENUM ('SETTLE','REFUND');

CREATE TABLE disputes (
  id             BIGSERIAL PRIMARY KEY,
  appointment_id BIGINT NOT NULL UNIQUE REFERENCES appointments(id),
  raised_by      BIGINT NOT NULL REFERENCES users(id),     -- patient, or doctor reporting a fake lead
  reason         dispute_reason NOT NULL,
  description    TEXT,
  resolution     dispute_resolution,
  admin_notes    TEXT,
  resolved_by    BIGINT REFERENCES users(id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at    TIMESTAMPTZ
);
```

### Entity relationships

```
users 1─1 doctor_profiles 1─1 wallets 1─* wallet_transactions
                    │  *─* areas (doctor_areas)        topup_requests *─1 doctor_profiles
users(patient) 1─* patient_posts 1─0..1 appointments *─1 doctor_profiles
appointments 1─* patient_alerts | ops_flags | appointment_status_history ; 1─0..1 disputes
(doctor, patient) 1─1 doctor_patient_links → first_appointment
```

---

## 3. State machines

### Post (lead)
```
POSTED ──accept (atomic)──▶ ACCEPTED
   ├──expires_at passed──▶ EXPIRED
   └──patient cancels────▶ CANCELLED
```
`MATCHED / VISIBLE` is **not stored**: it is the result of the feed query (§4) for a given doctor.

### Appointment
```
ACCEPTED ─doctor submits form─▶ PENDING_CALL ─ops "Mark Call Confirmed"─▶ CALL_CONFIRMED
   │                               │                                             │
   └──────── cancel / fake ───────┴──────────────▶ REFUNDED / CANCELLED          │
                                                                                 ▼
                         arrival alert at scheduled_at: YES ─▶ ARRIVED
                                                    NOT_YET / silent 30 min ─▶ ops_flag (status unchanged)
                                                                                 │
                                  doctor "Session End" (allowed from CALL_CONFIRMED or ARRIVED)
                                                                                 ▼
                                                                            COMPLETED
                                     completion alert: YES ─▶ SETTLED   (HOLD → DEDUCT)
                                              REPORT_ISSUE ─▶ DISPUTED ─admin─▶ SETTLED | REFUNDED
                                              silent 24 h ─▶ SETTLED (auto) + ops_flag
```

**Allowed transitions** (anything else is rejected with `409 INVALID_TRANSITION`):

| From | To | Actor |
|---|---|---|
| ACCEPTED | PENDING_CALL | doctor (appointment form) |
| ACCEPTED, PENDING_CALL, CALL_CONFIRMED | REFUNDED | admin (fake lead / no-show / patient cancelled) |
| ACCEPTED, PENDING_CALL | CANCELLED | doctor cancels → admin decides refund (MVP: no auto-refund, to stop lead-hoarding) |
| PENDING_CALL | CALL_CONFIRMED | admin/ops |
| CALL_CONFIRMED | ARRIVED | patient (alert YES) |
| CALL_CONFIRMED, ARRIVED | COMPLETED | doctor (Session End) |
| COMPLETED | SETTLED | patient YES / system after 24 h / admin |
| COMPLETED | DISPUTED | patient REPORT_ISSUE |
| DISPUTED | SETTLED / REFUNDED | admin |

**Repeat sessions** (`is_lead_session = false`, `lead_fee = 0`): the doctor books them directly
(`ACCEPTED` → `PENDING_CALL` skipped → goes straight to `CALL_CONFIRMED`). Patient alerts still fire. Settling them moves no money.

---

## 4. Core logic

### 4.1 Lead feed (visibility)
A post is visible to doctor **D** when all of these hold:
1. `D.verification_status = 'APPROVED'`, user active, `is_accepting_leads`
2. `post.status = 'POSTED'` and `post.expires_at > now()`
3. `post.city_id = D.city_id`
4. `post.area_id ∈ D.areas` **OR** `haversine(D.base, post.coords or area centroid) <= D.travel_radius_km`
5. `wallet.available_balance >= effective_fee(D, post)`, where `effective_fee` is 0 if a link already exists for (D, patient)

```sql
SELECT p.id, p.patient_name_initial, a.name AS area, p.condition_text, p.preferred_slot,
       p.offered_rate, p.lead_fee, dist_km
FROM patient_posts p
LEFT JOIN areas a ON a.id = p.area_id
CROSS JOIN LATERAL (SELECT haversine_km(:d_lat, :d_lng,
                    COALESCE(p.lat, a.lat), COALESCE(p.lng, a.lng)) AS dist_km) d
WHERE p.status = 'POSTED' AND p.expires_at > now()
  AND p.city_id = :d_city
  AND (p.area_id IN (SELECT area_id FROM doctor_areas WHERE doctor_id = :d)
       OR d.dist_km <= :d_radius)
  AND p.lead_fee <= :available_balance   -- relaxed for linked patients in app code
ORDER BY p.created_at DESC;
```
Before acceptance the feed shows **only**: first name/initial, area, condition, slot, rate, fee, and distance.
The phone number and address are shown only once the doctor has accepted.

### 4.2 Accept lead: one DB transaction, race-safe
```
BEGIN;
  UPDATE patient_posts SET status='ACCEPTED', accepted_by=:d, accepted_at=now()
   WHERE id=:post AND status='POSTED' AND expires_at > now()
   RETURNING patient_id, lead_fee;                          -- 0 rows → 409 LEAD_TAKEN
  fee := link_exists(:d, patient_id) ? 0 : lead_fee
  UPDATE wallets SET available_balance = available_balance - fee,
                     held_balance      = held_balance + fee
   WHERE doctor_id=:d AND available_balance >= fee
   RETURNING *;                                             -- 0 rows → ROLLBACK, 402 INSUFFICIENT_BALANCE
  INSERT appointments (..., is_lead_session = fee > 0, lead_fee = fee, status='ACCEPTED');
  INSERT wallet_transactions (type='HOLD', amount=fee, ...)  -- skipped when fee = 0
  INSERT appointment_status_history ...
COMMIT;
```
The `WHERE status='POSTED'` conditional update means that if two doctors tap Accept at once, only the first one wins.

### 4.3 Wallet operations (each in one transaction, each writes a ledger row with balances-after)
| Op | available | held | Trigger |
|---|---|---|---|
| TOPUP | +amt | | admin approves top-up request |
| HOLD | −fee | +fee | accept lead |
| DEDUCT | | −fee | appointment → SETTLED |
| REFUND | +fee | −fee | appointment → REFUNDED |
| ADJUSTMENT | ±amt | | admin, note mandatory |

Partial unique indexes on `wallet_transactions` make DEDUCT/REFUND idempotent, so a retried request cannot double-charge.

### 4.4 Scheduled jobs (cron every 5 min)
- **Arrival alert:** at `scheduled_at` for `CALL_CONFIRMED` appointments, create an `ARRIVAL_CHECK` alert (in-app + SMS).
  If the patient answers `NOT_YET`, or there is no answer within 30 min → `ops_flags`. A reminder is sent at +15 min.
- **Completion timeout:** `COMPLETED` for 24 h with no response → auto-SETTLE + `COMPLETION_NO_RESPONSE` flag.
- **Post expiry:** `POSTED` past `expires_at` → `EXPIRED`.
- **Stale acceptance:** `ACCEPTED` with no appointment form after 2 h → ops flag.

---

## 5. API (REST, JSON, `/api/v1`)

Auth: patients use OTP → JWT (or session cookie); doctors use phone OTP + password; admins use email + password.
Every endpoint checks the role, and checks ownership (a doctor sees only their own appointments and wallet).

### Auth
| Method | Path | Role | Purpose |
|---|---|---|---|
| POST | `/auth/otp/request` | public | `{phone}` → send OTP (rate-limited: 3 per 10 min per phone) |
| POST | `/auth/otp/verify` | public | `{phone, code, role?}` → token; creates the patient user on first login |
| POST | `/auth/login` | public | doctor/admin password login |
| POST | `/auth/logout` | any | |
| GET  | `/me` | any | profile + role |

### Reference
| GET | `/cities` · `/cities/:id/areas` | public | dropdowns |

### Patient
| Method | Path | Purpose |
|---|---|---|
| POST | `/patient/posts` | create post `{name, city_id, area_id, lat?, lng?, address_note, condition_text, condition_tag, preferred_slot, preferred_date, offered_rate}` → returns computed `lead_fee`-free view |
| GET  | `/patient/posts` | my posts + status |
| POST | `/patient/posts/:id/cancel` | only while POSTED |
| GET  | `/patient/appointments` | active + past, with doctor name/photo/experience after acceptance |
| GET  | `/patient/appointments/:id` | tracker timeline |
| GET  | `/patient/alerts/pending` | open arrival/completion prompts |
| POST | `/patient/alerts/:id/respond` | `{response: YES \| NOT_YET \| REPORT_ISSUE, reason?, description?}` |

### Doctor
| Method | Path | Purpose |
|---|---|---|
| POST | `/doctor/register` | multipart: profile fields + CNIC front/back, degree, license files |
| GET/PATCH | `/doctor/profile` | city/areas/radius/base location, `is_accepting_leads` (editing documents resets verification to PENDING) |
| GET  | `/doctor/wallet` | `{available, held, total}` |
| GET  | `/doctor/wallet/transactions?cursor=` | ledger |
| POST | `/doctor/wallet/topups` | multipart `{amount, method, sender_account, txn_reference, screenshot}` |
| GET  | `/doctor/wallet/topups` | my requests + status |
| GET  | `/doctor/leads` | filtered feed (§4.1); 403 if not APPROVED |
| POST | `/doctor/leads/:postId/accept` | §4.2 → appointment with patient contact |
| GET  | `/doctor/appointments?status=` | my appointments |
| PUT  | `/doctor/appointments/:id/details` | appointment form `{scheduled_at, agreed_rate, notes}` → PENDING_CALL |
| POST | `/doctor/appointments/:id/end` | Session End → COMPLETED + completion alert |
| POST | `/doctor/appointments/:id/cancel` | `{reason}` |
| POST | `/doctor/appointments/:id/report-fake` | opens dispute `FAKE_LEAD` for admin refund |
| POST | `/doctor/patients/:patientId/sessions` | book repeat session `{scheduled_at, agreed_rate}` (needs an existing link; fee 0) |

### Admin / Ops
| Method | Path | Purpose |
|---|---|---|
| GET  | `/admin/doctors?status=PENDING` | verification queue (signed URLs for documents) |
| POST | `/admin/doctors/:id/approve` · `/reject {reason}` | creates the wallet on approval |
| GET  | `/admin/topups?status=PENDING` | top-up queue |
| POST | `/admin/topups/:id/approve` · `/reject {reason}` | approve → TOPUP ledger row |
| GET  | `/admin/call-queue` | PENDING_CALL appointments with doctor details + patient phone |
| POST | `/admin/appointments/:id/confirm-call` | → CALL_CONFIRMED (+ optional corrected time/rate) |
| GET  | `/admin/appointments?status=&date=` | live session monitor |
| GET  | `/admin/flags?open=true` | ops flags |
| POST | `/admin/flags/:id/resolve` | `{note}` |
| GET  | `/admin/disputes?open=true` | dispute queue |
| POST | `/admin/disputes/:id/resolve` | `{resolution: SETTLE \| REFUND, notes}` |
| POST | `/admin/appointments/:id/refund` · `/settle` | manual override |
| POST | `/admin/wallets/:doctorId/adjust` | `{amount, direction, note}` |
| GET  | `/admin/stats` | today: posts, accepted, settled, revenue (sum of DEDUCT), open disputes |

### Error contract
`{ "error": { "code": "LEAD_TAKEN", "message": "…", "message_ur": "…" } }`.
Codes include `OTP_INVALID`, `OTP_LOCKED`, `NOT_VERIFIED`, `INSUFFICIENT_BALANCE`, `LEAD_TAKEN`, `INVALID_TRANSITION`, and `FORBIDDEN`.

---

## 6. Security & ops notes
- CNIC, degree and screenshot files go in **private** object storage; admins get short-lived signed URLs only.
- OTPs are stored hashed, expire after 5 min, and lock after 5 attempts. Request rate limits apply per phone and per IP.
- Patient phone and address stay hidden until a doctor accepts. Only the assigned doctor and ops can see them after that.
- Every money mutation runs in a DB transaction and writes a ledger row. Balances can be audited by summing the ledger.
- Status changes go through one `transition(appointment, to, actor)` service function, which enforces the table in §3 and writes history.

## 7. Open decisions (defaults chosen; easy to change)
1. Auto-settle after 24 h of patient silence: **yes**, with an ops flag.
2. Doctor self-cancel after accepting: **no auto-refund**; admin decides.
3. Repeat sessions skip the ops call: **yes**.
4. Same doctor accepting a new post from a linked patient: **fee 0**.
5. SMS/OTP provider (e.g. a Pakistani SMS gateway or Twilio): stub in dev that logs the OTP to the console.

---

## 8. As implemented (Flutter + Supabase)

The REST design above is implemented as **Supabase RPCs** (Postgres functions called through `supabase.rpc()`).
Differences from §2/§5:

- **Identity:** `auth.users` (Supabase Auth: phone OTP for patients and doctors, email + password for ops) plus
  `public.profiles(role)`. Every new user is a `PATIENT`. `register_doctor()` promotes the user to `DOCTOR`.
  `ADMIN` can only be granted through SQL.
- **No client writes:** RLS allows `SELECT` only. Every mutation is a `SECURITY DEFINER` RPC that checks the role and ownership.
  Wallet and state helpers live in the unexposed `internal` schema.
- **Doctor–patient link** is created when the first lead session **settles**, not when the lead is accepted, so a refunded or fake lead never makes later leads free.
- **Re-opened leads:** when a doctor cancels, the post goes back to `POSTED`, and the hold stays until an admin refunds or settles it.
  `appointments.post_id` is unique only among non-cancelled rows.
- **Scheduler:** `pg_cron` runs `internal.run_scheduled_jobs()` every 5 minutes (arrival alerts, re-asks, flags, 24 h auto-settle, post expiry).
- **Realtime:** `patient_alerts` and `appointments` are published, so prompts appear live in the patient app.

| REST (§5) | RPC / query |
|---|---|
| POST /auth/otp/request · verify | `auth.signInWithOtp` / `auth.verifyOTP` |
| POST /patient/posts | `create_post` |
| POST /patient/posts/:id/cancel | `cancel_post` |
| GET /patient/appointments | `patient_appointments` |
| POST /patient/alerts/:id/respond | `respond_alert` |
| POST /doctor/register | storage upload → `register_doctor` |
| PATCH /doctor/profile | `update_doctor_settings` |
| GET /doctor/leads | `get_lead_feed` |
| POST /doctor/leads/:id/accept | `accept_lead` |
| PUT /doctor/appointments/:id/details | `submit_appointment_details` |
| POST /doctor/appointments/:id/end | `end_session` |
| POST …/cancel · …/report-fake | `doctor_cancel_appointment` · `report_fake_lead` |
| POST /doctor/patients/:id/sessions | `book_repeat_session` (+ `doctor_linked_patients`) |
| GET /doctor/wallet · transactions | `select` on `wallets` / `wallet_transactions` (RLS) |
| POST /doctor/wallet/topups | storage upload → `request_topup` |
| Admin doctors / top-ups | `admin_doctor_queue`, `admin_review_doctor`, `admin_topup_queue`, `admin_review_topup` |
| Admin call queue / live / disputes | `admin_appointments(statuses[])`, `admin_flagged_appointments`, `admin_confirm_call`, `admin_settle_appointment`, `admin_refund_appointment`, `admin_resolve_dispute`, `admin_resolve_flag`, `admin_adjust_wallet`, `admin_stats` |
