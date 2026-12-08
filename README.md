# ہم-Dard (Hum-Dard)

An on-demand home-physiotherapy lead marketplace. Patients post their pain and a per-session budget. Verified
physiotherapists nearby accept the lead. The platform charges a **one-time lead fee** from the doctor's prepaid
wallet for the first session with each new patient. Repeat sessions have no platform fee.

| Session rate offered | Lead fee |
|---|---|
| ≤ Rs. 1,500 | Rs. 350 |
| Rs. 1,501 – 2,500 | Rs. 600 |
| ≥ Rs. 2,501 | Rs. 1,000 |

**Stack:** Flutter (Android / iOS / web, mobile-first) + Supabase (Postgres, Auth phone OTP, Storage, Realtime, pg_cron).

```
docs/DESIGN.md               data model, state machine, API design (and how it maps to Supabase)
supabase/migrations/         schema → business-logic RPCs → RLS → storage/realtime/cron
supabase/seed.sql            starter city and area data
supabase/migrations/*pakistan_locations.sql Pakistan city and locality catalogue
supabase/tests/              end-to-end lifecycle test of the SQL (runs on PGlite, no Docker needed)
app/                         Flutter app (patient, doctor and ops portals in one app, role-routed)
```

## How it works

```
POSTED ─accept (fee HOLD)─▶ ACCEPTED ─appointment form─▶ PENDING_CALL ─ops call─▶ CALL_CONFIRMED
   ─patient "arrived? Yes"─▶ ARRIVED ─doctor "Session End"─▶ COMPLETED
   ─patient "completed? Yes"─▶ SETTLED (fee DEDUCTED)        "Report issue"─▶ DISPUTED ─admin─▶ SETTLED | REFUNDED
```

- **Money never moves from the client.** All wallet and status changes are `SECURITY DEFINER` Postgres functions.
  Each one checks the caller's role and ownership, locks the rows involved, and writes an append-only ledger entry.
  RLS gives clients read-only access to their own rows.
- **Leads are race-safe.** If several doctors tap Accept, only the first succeeds; that one conditional update and the wallet hold happen in a single transaction.
- **Contact details are protected.** Doctors see only the first name, area, condition and rate until they accept.
  CNIC, degree and payment screenshots are kept in private storage buckets, and admins open them through short-lived signed URLs.
- **Scheduled jobs** run every 5 minutes through pg_cron:
  - sends the arrival check at the scheduled time and asks again 15 minutes after "Not yet";
  - flags appointments where the patient hasn't answered for 30 minutes;
  - auto-settles a completed session after 24 hours of patient silence;
  - flags leads that were accepted but have had no appointment form for 2 hours;
  - expires unclaimed posts after 48 hours.

## Run locally

### 1. Backend (Supabase)
Requires Docker and the [Supabase CLI](https://supabase.com/docs/guides/cli).
```bash
supabase start            # applies migrations + seed.sql
supabase status           # note the API URL and anon key
```
Local phone login uses fixed test numbers (no SMS is sent). They are listed in `supabase/config.jsonc` under `auth.sms.test_otp`.
For example, enter `0300 1111111` and the code `123456`.

To create an ops/admin user: in Studio (http://localhost:54323), go to Authentication → Add user (email + password). Then run:
```sql
update public.profiles set role = 'ADMIN' where email = 'ops@example.com';
```

### 2. App (Flutter)
```bash
cd app
flutter create . --platforms=android,ios,web --project-name humdard   # first time only: generates platform folders
flutter pub get
flutter run --dart-define=SUPABASE_URL=http://127.0.0.1:54321 --dart-define=SUPABASE_ANON_KEY=<anon key>
```
Optional defines: `TOPUP_ACCOUNT_NO`, `TOPUP_ACCOUNT_TITLE`, `HELPLINE`.

Location permissions (needed only for "Use my current location"):
- **Android** `android/app/src/main/AndroidManifest.xml`: add `<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>`
- **iOS** `ios/Runner/Info.plist`: add `NSLocationWhenInUseUsageDescription`

### 3. Database tests
```bash
cd supabase/tests && npm install && npm test
```
This runs the whole lifecycle against real Postgres (PGlite, in-process) with Supabase's `auth` schema stubbed:
- registration and verification;
- top-ups;
- fee slabs;
- feed filtering by city, area, radius and balance;
- concurrent accept;
- HOLD → DEDUCT / REFUND;
- both patient prompts;
- disputes, cancellations and fake leads;
- free repeat sessions;
- every scheduler job;
- a ledger replay that must equal the wallet balances.

### Without Docker (Windows, everything on one PC)
`local/` runs a Supabase-compatible stack from portable binaries: PostgreSQL 17, PostgREST, and a Node gateway for auth, storage, realtime and the scheduler.
```bash
cd local && npm install
node hum.mjs setup        # create + migrate the database
node hum.mjs build-web    # Flutter web build
node hum.mjs start        # app http://localhost:3000 · API :54321 · OTP 123456 · ops admin@humdard.local / admin123
node hum.mjs build-apk http://<PC-IP>:54321   # Android APK → humdard.apk
```
End-to-end browser test of every flow: `cd e2e && npm install && node wipe.mjs && node flow.mjs`. Screenshots go to `e2e/shots/`.

## Deploy as one container (any Docker host / hosting panel)
The root `Dockerfile` packs PostgreSQL, PostgREST, the gateway and the prebuilt web app (`deploy/web`) behind **one port** (`$PORT`, default 8000). Keep `/data` on a persistent volume. It holds the database, uploads and the secrets generated on first boot.

- **Ops login:** `admin@humdard.local`. The password is in `/data/admin-password.txt`, or set it with `ADMIN_EMAIL` / `ADMIN_PASSWORD`.
- **Optional env:** `PUBLIC_URL`, `HUMDARD_JWT_SECRET`, `HUMDARD_OTP`. `HUMDARD_OTP` is `123456` by default (demo OTP until an SMS provider is connected); set it to `random` for random codes.
- **Rebuild the web app** after changing app code: `node local/hum.mjs build-deploy`.
- **Android:** `node local/hum.mjs build-apk https://<your-domain>`.

Location pickers search Pakistani cities, administrative districts attached to those city records, and mapped neighbourhoods. The bundled `pak_geodata` catalogue covers 136 cities and 3,953 mapped areas (79 major cities); it is not a complete list of every district, tehsil, village or union council. GPS matching uses the bundled offline area centroids; a street address is filled when the device geocoder can resolve one. `pak_geodata` is MIT licensed; attribution is included in the location seed migration.

## Going to production (hosted Supabase)
1. Create a Supabase project, then run `supabase link` and `supabase db push`. Enable the **pg_cron** extension (Dashboard → Database → Extensions) before pushing.
2. Turn on an SMS provider for phone auth. For Pakistani gateways, use the **Send SMS Auth Hook**. Remove the `test_otp` numbers.
3. Under Auth settings, turn off email signups: staff accounts are created by invite only.
4. Build: `flutter build apk` / `flutter build web --dart-define=...`.

## Not in this MVP (next steps)
- Push or SMS delivery of the patient prompts. Today they arrive in-app over Realtime; add FCM, or an SMS/WhatsApp Edge Function triggered by `patient_alerts` inserts.
- Automated payment-gateway top-ups. Top-ups are approved manually today.
- Ratings and reviews. Doctor payout of patient fees is out of scope, since patients pay the doctor directly.
- Urdu-first localisation with `flutter_localizations`. Labels today are inline bilingual (English · اردو).
