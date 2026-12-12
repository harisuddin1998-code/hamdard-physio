import { PGlite } from '@electric-sql/pglite';
import fs from 'node:fs';
import path from 'node:path';

const root = process.argv[2];
const db = new PGlite();
let pass = 0, fail = 0;
const ok = (cond, msg) => { if (cond) { pass++; console.log('  ✓', msg); } else { fail++; console.log('  ✗', msg); } };

// ── Supabase stubs ──
await db.exec(`
  create role anon nologin; create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key default gen_random_uuid(), phone text, email text,
                           raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
`);
for (const f of ['20261205000001_schema.sql', '20261205000002_functions.sql', '20261205000003_rls.sql']) {
  await db.exec(fs.readFileSync(path.join(root, 'supabase/migrations', f), 'utf8'));
}
await db.exec(fs.readFileSync(path.join(root, 'supabase/seed.sql'), 'utf8'));
console.log('migrations + seed applied');

const one = async (sql, params) => (await db.query(sql, params)).rows[0];
const as = async (uid, sql, params) => {
  await db.query(`select set_config('request.jwt.claim.sub', $1, false)`, [uid ?? '']);
  return (await db.query(sql, params)).rows;
};
const expectErr = async (uid, sql, params, code) => {
  try { await as(uid, sql, params); ok(false, `expected ${code}`); }
  catch (e) { ok(e.message === code, `rejects with ${code} (got ${e.message})`); }
};
const newUser = async (phone, email) =>
  (await one(`insert into auth.users (phone, email) values ($1, $2) returning id`, [phone, email])).id;
const wallet = async (doc) => one(`select available_balance a, held_balance h from wallets where doctor_id = $1`, [doc]);
const status = async (id) => (await one(`select status from appointments where id = $1`, [id])).status;
const area = async (city, name) => (await one(`select id from areas where city_id=$1 and name=$2`, [city, name])).id;
const sysRun = async () => as(null, `select internal.run_scheduled_jobs() r`);

const admin = await newUser(null, 'ops@humdard.pk');
await db.query(`update profiles set role='ADMIN' where id=$1`, [admin]);
const pat = await newUser('923001111111');
const pat2 = await newUser('923002222222');
const pat3 = await newUser('923003333333');
const docA = await newUser('923101111111');
const docB = await newUser('923102222222');   // Karachi
const docC = await newUser('923103333333');   // Lahore, not yet approved
const dha5 = await area(1, 'DHA Phase 5'), gulberg = await area(1, 'Gulberg III'), johar = await area(1, 'Johar Town');
const clifton = await area(2, 'Clifton');

const reg = (uid, cnic, city, areas, lat, lng) => as(uid,
  `select register_doctor($1,$2,$3,$4,'DPT',$5,'PMDC-1',null,5,'MALE',$6,$7,5,$8,$9,'EASYPAISA','03001234567','Dr Test')`,
  ['Dr ' + cnic, cnic, `${uid}/cnic_f.jpg`, `${uid}/cnic_b.jpg`, `${uid}/degree.pdf`, city, areas, lat, lng]);

console.log('\n1. Doctor registration & verification');
await expectErr(docA, `select register_doctor('x','35202-1234567-1','evil/path.jpg','x','DPT','x',null,null,1,null,1,'{1}',5,null,null,'EASYPAISA','1','x')`, [], 'INVALID_DOCUMENT_PATH');
await expectErr(docA, `select register_doctor('x','35202-1111111-1','${docA}/a','${docA}/b','DPT','${docA}/c',null,null,1,null,1,$1,5,null,null,'EASYPAISA','1','x')`, [[clifton]], 'INVALID_AREA');
await reg(docA, '35202-1111111-1', 1, [dha5], 31.4697, 74.4093);
await reg(docB, '42101-2222222-2', 2, [clifton], 24.81, 67.03);
await reg(docC, '35202-3333333-3', 1, [gulberg], 31.5115, 74.3463);
const docD = await newUser('923104444444');
await expectErr(docD, `select register_doctor('x','35202-1111111-1','${docD}/a','${docD}/b','DPT','${docD}/c',null,null,1,null,1,$1,5,null,null,'EASYPAISA','1','x')`, [[dha5]], 'CNIC_ALREADY_REGISTERED');
ok((await one(`select role from profiles where id=$1`, [docD])).role === 'PATIENT', 'failed registration rolls back role change');
ok((await one(`select role from profiles where id=$1`, [docA])).role === 'DOCTOR', 'registering promotes profile to DOCTOR');
await expectErr(docA, `select * from get_lead_feed()`, [], 'NOT_VERIFIED');
await expectErr(docA, `select admin_review_doctor($1, true)`, [docA], 'FORBIDDEN');
await as(admin, `select admin_review_doctor($1, true)`, [docA]);
await as(admin, `select admin_review_doctor($1, true)`, [docB]);
await expectErr(admin, `select admin_review_doctor($1, false)`, [docC], 'REASON_REQUIRED');

console.log('\n2. Wallet top-up');
const t1 = (await as(docA, `select request_topup(1000,'EASYPAISA','03001234567','tid-001',$1) id`, [`${docA}/ss.jpg`]))[0].id;
await expectErr(docA, `select request_topup(1000,'EASYPAISA','x','TID-001',$1)`, [`${docA}/ss2.jpg`], 'DUPLICATE_TXN_REFERENCE');
await as(admin, `select admin_review_topup($1, true)`, [t1]);
await expectErr(admin, `select admin_review_topup($1, true)`, [t1], 'NOT_PENDING');
ok(JSON.stringify(await wallet(docA)) === '{"a":1000,"h":0}', 'top-up credited: available 1000');

console.log('\n3. Patient post & fee slabs');
ok((await one(`select internal.lead_fee_for(1500) a, internal.lead_fee_for(1501) b, internal.lead_fee_for(2500) c, internal.lead_fee_for(2501) d`))
   .a === 350, 'slab 1500 → 350');
const s = await one(`select internal.lead_fee_for(1501) b, internal.lead_fee_for(2500) c, internal.lead_fee_for(2501) d, internal.lead_fee_for(3500) e`);
ok(s.b === 600 && s.c === 600 && s.d === 1000 && s.e === 1000, 'slabs 1501/2500 → 600, 2501/3500 → 1000');
const mkPost = (uid, rate, areaId, name = 'Ali Khan') => as(uid,
  `select create_post($1,1,$2,null,null,'House 12, Street 4','Lower back pain for 3 weeks','BACK_PAIN','EVENING',null,$3) id`,
  [name, areaId, rate]).then(r => r[0].id);
const post1 = await mkPost(pat, 2000, dha5);
ok((await one(`select lead_fee, contact_phone from patient_posts where id=$1`, [post1])).lead_fee === 600, 'post 2000 → fee 600 stored');
await expectErr(docA, `select create_post('x',1,1,null,null,null,'back pain','x','x',null,2000)`, [], 'FORBIDDEN');

console.log('\n4. Lead feed filtering');
let feedA = await as(docA, `select * from get_lead_feed()`);
ok(feedA.some(r => r.post_id == post1), 'doctor A (Lahore, DHA5) sees post');
ok(feedA[0].patient_first_name === 'Ali' && !('contact_phone' in feedA[0]) && !('medical_history' in feedA[0]), 'feed masks surname, phone and medical history');
ok((await as(docB, `select * from get_lead_feed()`)).length === 0, 'doctor B (Karachi) does not see it');
await as(admin, `select admin_review_doctor($1, true)`, [docC]);
ok((await as(docC, `select * from get_lead_feed()`)).length === 0, 'doctor C (Gulberg, ~6km, radius 5, Rs.0 wallet) does not see it');
await db.query(`update doctor_profiles set travel_radius_km = 10 where user_id=$1`, [docC]);
await db.query(`update wallets set available_balance = 600 where doctor_id=$1`, [docC]);
ok((await as(docC, `select * from get_lead_feed()`)).length === 1, 'doctor C sees it once radius 10km & balance 600');
await db.query(`update wallets set available_balance = 0 where doctor_id=$1`, [docC]);

console.log('\n5. Accept (race-safe, HOLD)');
const appt1 = (await as(docA, `select accept_lead($1) id`, [post1]))[0].id;
ok(JSON.stringify(await wallet(docA)) === '{"a":400,"h":600}', 'fee 600 moved to HOLD');
await expectErr(docC, `select accept_lead($1)`, [post1], 'LEAD_TAKEN');
ok((await as(docA, `select * from get_lead_feed()`)).length === 0, 'accepted lead leaves the feed');
ok((await as(docA, `select count(*)::int n from patient_posts where id=$1`, [post1]))[0].n === 1, 'accepting doctor can now read full post');
await expectErr(docA, `select end_session($1)`, [appt1], 'INVALID_TRANSITION');

console.log('\n6. Appointment form → call confirm → arrival → session end → settle');
await expectErr(docA, `select submit_appointment_details($1, now() - interval '1 hour', 2000)`, [appt1], 'INVALID_SCHEDULE');
await as(docA, `select submit_appointment_details($1, now() + interval '2 hours', 2000, 'Bring TENS')`, [appt1]);
ok(await status(appt1) === 'PENDING_CALL', 'status PENDING_CALL');
ok((await as(admin, `select admin_appointments('{PENDING_CALL}') j`))[0].j.length === 1, 'appears in call queue');
await expectErr(docA, `select end_session($1)`, [appt1], 'TOO_EARLY');
await as(admin, `select admin_confirm_call($1)`, [appt1]);
ok(await status(appt1) === 'CALL_CONFIRMED', 'status CALL_CONFIRMED');
await db.query(`update appointments set scheduled_at = now() - interval '1 minute' where id=$1`, [appt1]);
let jr = (await sysRun())[0].r;
ok(jr.arrival_alerts === 1, 'scheduler sends arrival alert');
let alert = (await as(pat, `select patient_appointments() j`))[0].j[0].pending_alert;
ok(alert?.type === 'ARRIVAL_CHECK', 'patient sees arrival prompt');
await expectErr(pat2, `select respond_alert($1,'YES')`, [alert.id], 'NOT_FOUND');
ok((await as(pat, `select respond_alert($1,'NOT_YET') r`, [alert.id]))[0].r === 'FLAGGED', 'Not Yet → flagged for ops');
ok((await as(admin, `select admin_flagged_appointments() j`))[0].j.length === 1, 'ops sees flagged appointment');
jr = (await sysRun())[0].r;
ok(jr.arrival_reasks === 0, 'no re-ask within 15 min');
await db.query(`update patient_alerts set responded_at = now() - interval '16 minutes' where id=$1`, [alert.id]);
jr = (await sysRun())[0].r;
ok(jr.arrival_reasks === 1, 're-asks 15 min after Not Yet');
alert = (await as(pat, `select patient_appointments() j`))[0].j[0].pending_alert;
ok((await as(pat, `select respond_alert($1,'YES') r`, [alert.id]))[0].r === 'ARRIVED', 'Yes → ARRIVED');
ok((await one(`select count(*)::int n from ops_flags where is_open`)).n === 0, 'arrival flags auto-resolved');
await as(docA, `select end_session($1)`, [appt1]);
ok(await status(appt1) === 'COMPLETED', 'Session End → COMPLETED');
alert = (await as(pat, `select patient_appointments() j`))[0].j[0].pending_alert;
ok(alert?.type === 'COMPLETION_CHECK', 'patient gets completion prompt');
await expectErr(pat, `select respond_alert($1,'NOT_YET')`, [alert.id], 'INVALID_RESPONSE');
ok((await as(pat, `select respond_alert($1,'YES') r`, [alert.id]))[0].r === 'SETTLED', 'Yes → SETTLED');
ok(JSON.stringify(await wallet(docA)) === '{"a":400,"h":0}', 'held 600 deducted (platform revenue)');
ok((await one(`select count(*)::int n from doctor_patient_links where doctor_id=$1 and patient_id=$2`, [docA, pat])).n === 1, 'doctor–patient link created');
await expectErr(pat, `select respond_alert($1,'YES')`, [alert.id], 'ALERT_ALREADY_ANSWERED');

console.log('\n7. Repeat sessions are free');
const rep = (await as(docA, `select book_repeat_session($1, now() + interval '1 day', 2000) id`, [pat]))[0].id;
ok(await status(rep) === 'CALL_CONFIRMED', 'repeat session skips ops call');
ok((await one(`select session_number, lead_fee from appointments where id=$1`, [rep])).session_number === 2, 'session #2');
await db.query(`update appointments set scheduled_at = now() where id=$1`, [rep]);
await as(docA, `select end_session($1)`, [rep]);
alert = (await as(pat, `select patient_appointments() j`))[0].j.find(x => x.id == rep).pending_alert;
await as(pat, `select respond_alert($1,'YES')`, [alert.id]);
ok(JSON.stringify(await wallet(docA)) === '{"a":400,"h":0}', 'repeat session settled with Rs. 0 fee');
await expectErr(docB, `select book_repeat_session($1, now() + interval '1 day', 2000)`, [pat], 'NOT_YOUR_PATIENT');
const post2 = await mkPost(pat, 3500, dha5);
feedA = await as(docA, `select * from get_lead_feed()`);
ok(feedA.find(r => r.post_id == post2)?.lead_fee === 0, 'new post by linked patient shows fee 0 to same doctor');

console.log('\n8. Dispute → refund');
const postD = await mkPost(pat2, 1200, dha5, 'Sara Ahmed');
const apptD = (await as(docA, `select accept_lead($1) id`, [postD]))[0].id;
ok(JSON.stringify(await wallet(docA)) === '{"a":50,"h":350}', 'fee 350 on hold');
await as(docA, `select submit_appointment_details($1, now() + interval '10 minutes', 1200)`, [apptD]);
await as(admin, `select admin_confirm_call($1)`, [apptD]);
await as(docA, `select end_session($1)`, [apptD]);
alert = (await as(pat2, `select patient_appointments() j`))[0].j[0].pending_alert;
ok((await as(pat2, `select respond_alert($1,'REPORT_ISSUE','INCOMPLETE_SESSION','Left after 15 min') r`, [alert.id]))[0].r === 'DISPUTED', 'Report Issue → DISPUTED');
const disp = await one(`select id from disputes where appointment_id=$1`, [apptD]);
await as(admin, `select admin_resolve_dispute($1,'REFUND','Doctor admitted early exit')`, [disp.id]);
ok(await status(apptD) === 'REFUNDED' && JSON.stringify(await wallet(docA)) === '{"a":400,"h":0}', 'admin refund returns 350 to wallet');
ok((await one(`select count(*)::int n from doctor_patient_links where patient_id=$1`, [pat2])).n === 0, 'refunded lead creates no link');

console.log('\n9. Insufficient balance → nothing changes');
const postBig = await mkPost(pat3, 3000, dha5, 'Bilal');
ok(!(await as(docA, `select * from get_lead_feed()`)).some(r => r.post_id == postBig), 'unaffordable lead (fee 1000 > 400) hidden from feed');
await expectErr(docA, `select accept_lead($1)`, [postBig], 'INSUFFICIENT_BALANCE');
ok((await one(`select status from patient_posts where id=$1`, [postBig])).status === 'POSTED', 'post stays POSTED after failed accept (rolled back)');

console.log('\n10. Doctor cancel → lead re-opens; admin refund; another doctor accepts');
const postX = await mkPost(pat3, 1000, dha5, 'Bilal');
const apptX = (await as(docA, `select accept_lead($1) id`, [postX]))[0].id;
await expectErr(docA, `select doctor_cancel_appointment($1, '')`, [apptX], 'REASON_REQUIRED');
await as(docA, `select doctor_cancel_appointment($1, 'Emergency')`, [apptX]);
ok((await one(`select status from patient_posts where id=$1`, [postX])).status === 'POSTED', 'post back in feed');
ok(JSON.stringify(await wallet(docA)) === '{"a":50,"h":350}', 'hold kept pending admin decision');
await as(admin, `select admin_refund_appointment($1, 'Genuine emergency')`, [apptX]);
ok(JSON.stringify(await wallet(docA)) === '{"a":400,"h":0}', 'admin refunded the hold');
await db.query(`update wallets set available_balance = 1000 where doctor_id=$1`, [docC]);
const apptX2 = (await as(docC, `select accept_lead($1) id`, [postX]))[0].id;
ok(apptX2 > apptX, 'another doctor can accept the re-opened lead');

console.log('\n11. Fake lead report & auto-settle & stale flags');
await as(docC, `select report_fake_lead($1, 'Number switched off, address fake')`, [apptX2]);
ok(await status(apptX2) === 'DISPUTED', 'fake lead → DISPUTED');
const dispX = await one(`select id from disputes where appointment_id=$1`, [apptX2]);
await as(admin, `select admin_resolve_dispute($1,'REFUND','Verified fake')`, [dispX.id]);
ok(JSON.stringify(await wallet(docC)) === '{"a":1000,"h":0}', 'fake lead refunded');

const appt2 = (await as(docA, `select accept_lead($1) id`, [post2]))[0].id;   // fee 0 (linked)
ok(JSON.stringify(await wallet(docA)) === '{"a":400,"h":0}', 'linked patient new post: no hold');
await db.query(`update appointments set created_at = now() - interval '3 hours' where id=$1`, [appt2]);
jr = (await sysRun())[0].r;
ok(jr.stale_flags === 1, 'stale acceptance flagged after 2h');
await as(docA, `select submit_appointment_details($1, now() + interval '5 minutes', 3500)`, [appt2]);
ok((await one(`select count(*)::int n from ops_flags where appointment_id=$1 and is_open`, [appt2])).n === 0, 'stale flag auto-resolves on form submit');
await as(admin, `select admin_confirm_call($1)`, [appt2]);
await as(docA, `select end_session($1)`, [appt2]);
await db.query(`update appointments set ended_at = now() - interval '25 hours' where id=$1`, [appt2]);
jr = (await sysRun())[0].r;
ok(jr.auto_settled === 1 && await status(appt2) === 'SETTLED', 'auto-settled after 24h silence');

console.log('\n12. Admin adjust, stats & ledger integrity');
await as(admin, `select admin_adjust_wallet($1, 100, -1::smallint, 'Correction')`, [docA]);
await expectErr(admin, `select admin_adjust_wallet($1, 1000, -1::smallint, 'too much')`, [docA], 'WALLET_NEGATIVE');
const st = (await as(admin, `select admin_stats() j`))[0].j;
ok(st.revenue_total === 600, `revenue total = 600 (got ${st.revenue_total})`);
const bad = await one(`
  select count(*)::int n from wallets w where
    w.available_balance <> coalesce((select sum(case type when 'TOPUP' then amount when 'HOLD' then -amount
         when 'REFUND' then amount when 'ADJUSTMENT' then direction*amount else 0 end) from wallet_transactions t where t.wallet_id=w.id),0)
    and w.doctor_id not in ($1)`, [docC]);   // docC balance was set directly in this test
ok(bad.n === 0, 'ledger replays to the exact wallet balance');
const lastTx = await one(`select available_after from wallet_transactions t join wallets w on w.id=t.wallet_id where w.doctor_id=$1 order by t.id desc limit 1`, [docA]);
ok(lastTx.available_after === (await wallet(docA)).a, 'last ledger row matches balance');
ok((await one(`select count(*)::int n from appointment_status_history where appointment_id=$1`, [appt1])).n === 6, 'full status history recorded');

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
