-- ہم-Dard (Hum-Dard) — core schema
-- Money is integer PKR. Identity comes from Supabase auth.users; public.profiles holds the role.

-- ───────────── Enums ─────────────
create type public.user_role           as enum ('PATIENT','DOCTOR','ADMIN');
create type public.verification_status as enum ('PENDING','APPROVED','REJECTED');
create type public.payout_method       as enum ('EASYPAISA','JAZZCASH');
create type public.wallet_txn_type     as enum ('TOPUP','HOLD','DEDUCT','REFUND','ADJUSTMENT');
create type public.request_status      as enum ('PENDING','APPROVED','REJECTED');
create type public.post_status         as enum ('POSTED','ACCEPTED','EXPIRED','CANCELLED');
create type public.appt_status         as enum (
  'ACCEPTED','PENDING_CALL','CALL_CONFIRMED','ARRIVED','COMPLETED',
  'SETTLED','DISPUTED','REFUNDED','CANCELLED'
);
create type public.alert_type          as enum ('ARRIVAL_CHECK','COMPLETION_CHECK');
create type public.alert_response      as enum ('YES','NOT_YET','REPORT_ISSUE');
create type public.flag_type           as enum (
  'ARRIVAL_NOT_YET','ARRIVAL_NO_RESPONSE','COMPLETION_NO_RESPONSE','STALE_ACCEPTANCE','DOCTOR_CANCELLED','OTHER'
);
create type public.dispute_reason      as enum (
  'NO_SHOW','LATE','INCOMPLETE_SESSION','RATE_MISMATCH','BEHAVIOUR','FAKE_LEAD','OTHER'
);
create type public.dispute_resolution  as enum ('SETTLE','REFUND');

-- ───────────── Identity ─────────────
create table public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  role        public.user_role not null default 'PATIENT',
  phone       text unique,
  email       text,
  full_name   text,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

-- ───────────── Geography ─────────────
create table public.cities (
  id   serial primary key,
  name text not null unique
);

create table public.areas (
  id      serial primary key,
  city_id int not null references public.cities(id),
  name    text not null,
  lat     numeric(9,6) not null,
  lng     numeric(9,6) not null,
  unique (city_id, name)
);

-- ───────────── Doctors ─────────────
create table public.doctor_profiles (
  user_id              uuid primary key references public.profiles(id) on delete cascade,
  full_name            text not null,
  cnic_number          text not null unique check (cnic_number ~ '^\d{5}-\d{7}-\d$'),
  cnic_front_path      text not null,        -- storage path in bucket doctor-docs
  cnic_back_path       text not null,
  degree_title         text not null,        -- DPT / BSPT / MSPT …
  degree_doc_path      text not null,
  license_number       text,
  license_doc_path     text,
  experience_years     smallint not null check (experience_years between 0 and 60),
  gender               text check (gender in ('MALE','FEMALE','OTHER')),
  city_id              int not null references public.cities(id),
  base_lat             numeric(9,6),
  base_lng             numeric(9,6),
  travel_radius_km     smallint not null default 5 check (travel_radius_km between 1 and 50),
  payout_method        public.payout_method not null,
  payout_account_no    text not null,
  payout_account_title text not null,
  verification_status  public.verification_status not null default 'PENDING',
  rejection_reason     text,
  verified_by          uuid references public.profiles(id),
  verified_at          timestamptz,
  is_accepting_leads   boolean not null default true,
  created_at           timestamptz not null default now()
);
create index on public.doctor_profiles (verification_status, created_at);
create index on public.doctor_profiles (city_id) where verification_status = 'APPROVED';

create table public.doctor_areas (
  doctor_id uuid references public.doctor_profiles(user_id) on delete cascade,
  area_id   int  references public.areas(id),
  primary key (doctor_id, area_id)
);

-- ───────────── Wallet ─────────────
create table public.wallets (
  id                bigserial primary key,
  doctor_id         uuid not null unique references public.doctor_profiles(user_id),
  available_balance int not null default 0 check (available_balance >= 0),
  held_balance      int not null default 0 check (held_balance >= 0),
  updated_at        timestamptz not null default now()
);

create table public.topup_requests (
  id             bigserial primary key,
  doctor_id      uuid not null references public.doctor_profiles(user_id),
  amount         int not null check (amount between 500 and 200000),
  method         public.payout_method not null,
  sender_account text,
  txn_reference  text not null unique,
  screenshot_path text not null,             -- storage path in bucket topup-proofs
  status         public.request_status not null default 'PENDING',
  reviewed_by    uuid references public.profiles(id),
  reviewed_at    timestamptz,
  reject_reason  text,
  created_at     timestamptz not null default now()
);
create index on public.topup_requests (status, created_at);
create index on public.topup_requests (doctor_id, created_at desc);

-- ───────────── Leads & appointments ─────────────
create table public.patient_posts (
  id             bigserial primary key,
  patient_id     uuid not null references public.profiles(id),
  patient_name   text not null,
  contact_phone  text not null,               -- hidden from doctors until accepted
  city_id        int not null references public.cities(id),
  area_id        int references public.areas(id),
  lat            numeric(9,6),
  lng            numeric(9,6),
  address_note   text,                        -- hidden until accepted
  condition_text text not null check (length(condition_text) between 5 and 1000),
  condition_tag  text,
  preferred_slot text not null,               -- MORNING / AFTERNOON / EVENING
  preferred_date date,
  offered_rate   int not null check (offered_rate between 500 and 50000),
  lead_fee       int not null,                -- slab fee frozen at post time
  status         public.post_status not null default 'POSTED',
  accepted_by    uuid references public.doctor_profiles(user_id),
  accepted_at    timestamptz,
  expires_at     timestamptz not null default now() + interval '48 hours',
  created_at     timestamptz not null default now(),
  check (area_id is not null or (lat is not null and lng is not null))
);
create index on public.patient_posts (city_id, status, created_at desc);
create index on public.patient_posts (patient_id, created_at desc);

create table public.appointments (
  id                   bigserial primary key,
  post_id              bigint references public.patient_posts(id),  -- null for repeat sessions
  patient_id           uuid not null references public.profiles(id),
  doctor_id            uuid not null references public.doctor_profiles(user_id),
  session_number       int not null default 1,
  is_lead_session      boolean not null,
  lead_fee             int not null default 0 check (lead_fee >= 0),
  scheduled_at         timestamptz,
  agreed_rate          int check (agreed_rate between 500 and 50000),
  doctor_notes         text,
  status               public.appt_status not null default 'ACCEPTED',
  details_submitted_at timestamptz,
  call_confirmed_by    uuid references public.profiles(id),
  call_confirmed_at    timestamptz,
  arrived_at           timestamptz,
  ended_at             timestamptz,
  settled_at           timestamptz,
  cancelled_at         timestamptz,          -- set when the doctor cancels; survives later refund/settle
  cancel_reason        text,
  created_at           timestamptz not null default now()
);
-- one live appointment per lead; a doctor-cancelled appointment frees the post for re-acceptance
create unique index uq_appt_live_post on public.appointments (post_id)
  where post_id is not null and cancelled_at is null;
create index on public.appointments (status, scheduled_at);
create index on public.appointments (doctor_id, status);
create index on public.appointments (patient_id, status);

create table public.wallet_transactions (
  id               bigserial primary key,
  wallet_id        bigint not null references public.wallets(id),
  type             public.wallet_txn_type not null,
  amount           int not null check (amount > 0),
  direction        smallint not null default 1 check (direction in (-1, 1)),
  available_after  int not null,
  held_after       int not null,
  appointment_id   bigint references public.appointments(id),
  topup_request_id bigint references public.topup_requests(id),
  created_by       uuid references public.profiles(id),   -- null = system job
  note             text,
  created_at       timestamptz not null default now()
);
create index on public.wallet_transactions (wallet_id, created_at desc);
-- Idempotency guards: one HOLD and one closing entry per appointment, one TOPUP per request
create unique index uq_txn_hold  on public.wallet_transactions (appointment_id) where type = 'HOLD';
create unique index uq_txn_close on public.wallet_transactions (appointment_id) where type in ('DEDUCT','REFUND');
create unique index uq_txn_topup on public.wallet_transactions (topup_request_id) where type = 'TOPUP';

-- Lead fee is charged once per doctor–patient pair: the link is created when the first lead session settles.
create table public.doctor_patient_links (
  doctor_id            uuid references public.doctor_profiles(user_id),
  patient_id           uuid references public.profiles(id),
  first_appointment_id bigint not null references public.appointments(id),
  created_at           timestamptz not null default now(),
  primary key (doctor_id, patient_id)
);

create table public.appointment_status_history (
  id             bigserial primary key,
  appointment_id bigint not null references public.appointments(id),
  from_status    public.appt_status,
  to_status      public.appt_status not null,
  actor_id       uuid references public.profiles(id),
  note           text,
  created_at     timestamptz not null default now()
);
create index on public.appointment_status_history (appointment_id, created_at);

-- ───────────── Alerts, flags, disputes ─────────────
create table public.patient_alerts (
  id             bigserial primary key,
  appointment_id bigint not null references public.appointments(id),
  patient_id     uuid not null references public.profiles(id),
  type           public.alert_type not null,
  channel        text not null default 'IN_APP',
  sent_at        timestamptz not null default now(),
  response       public.alert_response,
  responded_at   timestamptz,
  closed_at      timestamptz             -- superseded/expired without a response
);
create index on public.patient_alerts (patient_id) where response is null and closed_at is null;
create index on public.patient_alerts (appointment_id, type, sent_at desc);

create table public.ops_flags (
  id              bigserial primary key,
  appointment_id  bigint not null references public.appointments(id),
  type            public.flag_type not null,
  details         text,
  is_open         boolean not null default true,
  resolved_by     uuid references public.profiles(id),
  resolution_note text,
  created_at      timestamptz not null default now(),
  resolved_at     timestamptz
);
create index on public.ops_flags (is_open, created_at);
create unique index uq_open_flag on public.ops_flags (appointment_id, type) where is_open;

create table public.disputes (
  id             bigserial primary key,
  appointment_id bigint not null unique references public.appointments(id),
  raised_by      uuid not null references public.profiles(id),
  reason         public.dispute_reason not null,
  description    text,
  resolution     public.dispute_resolution,
  admin_notes    text,
  resolved_by    uuid references public.profiles(id),
  created_at     timestamptz not null default now(),
  resolved_at    timestamptz
);
create index on public.disputes (created_at) where resolution is null;
