// End-to-end walkthrough of Hum-Dard in headless Chrome: one isolated browser session per role.
// Prereq: local stack running on a FRESH database:  cd local && node hum.mjs reset && node hum.mjs setup && node hum.mjs start
//   node flow.mjs      → screenshots in e2e/shots/
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';
import { launch, openAs, makePng, sleep } from './lib.mjs';

const db = new pg.Client({ connectionString: process.env.DB_URL || 'postgres://postgres@127.0.0.1:54322/postgres' });
await db.connect();
const q1 = async (sql, p) => (await db.query(sql, p)).rows[0];

const fx = path.resolve('fixtures');
fs.mkdirSync(fx, { recursive: true });
const IMG = {
  front: makePng(path.join(fx, 'cnic_front.png'), [30, 100, 200]),
  back: makePng(path.join(fx, 'cnic_back.png'), [60, 60, 160]),
  degree: makePng(path.join(fx, 'degree.png'), [200, 160, 40]),
  receipt: makePng(path.join(fx, 'easypaisa_receipt.png'), [40, 170, 90]),
};

let passed = 0;
const step = (s) => console.log(`\n▶ ${s}`);
const check = (cond, msg) => {
  if (!cond) throw new Error(`check failed: ${msg}`);
  passed++;
  console.log(`   ✓ ${msg}`);
};
const wallet = () => q1(`select available_balance::int a, held_balance::int h from wallets`);
const statusOf = async (id) => (await q1(`select status from appointments where id=$1`, [id])).status;
/** Fast-forward: pretend the visit time has arrived, then run the scheduler (as pg_cron would). */
async function visitTimeArrives(apptId) {
  await db.query(`update appointments set scheduled_at = now() - interval '1 minute' where id = $1`, [apptId]);
  await db.query('select internal.run_scheduled_jobs()');
}

const browser = await launch();
let doctor, admin, patient, patient2;

async function phoneLogin(d, roleButton, phone) {
  await d.tap(roleButton);
  await d.fill('0300 1234567', phone);
  await d.tap('Send code');
  await d.waitFor('Enter the 6-digit code');
  await d.type('123456'); // auto-verifies at 6 digits
  await sleep(2500);
}

async function postNeed(p, { name, tag, condition, area, budget, gender, cnic, medical }) {
  await p.tap('Post your need', { wait: 1200 });
  await p.fill('e.g. Ayesha Khan', name);
  await p.tap(gender, { exact: true });
  await p.fill('35202-1234567-1', cnic);
  await p.scrollTo('CNIC photo (front)');
  await p.upload('CNIC photo (front)', IMG.front);
  await p.tap(tag);
  await p.fill('e.g. Lower back pain', condition);
  if (medical) {
    await p.tap('I have a medical condition', { wait: 800 });
    await p.fill('e.g. Diabetes', medical);
  }
  await p.scrollTo('Search city or district');
  await p.pick('Search city or district', 'Lahore', 'District: Lahore');
  await p.scrollTo('Search area or neighbourhood');
  await p.pick('Search area or neighbourhood', area, area, { resultOpts: { role: 'button', exact: true } });
  await p.scrollTo('e.g. House 12');
  await p.fill('e.g. House 12', 'House 45, Street 7, Block K');
  await p.scrollTo('Your budget per session');
  await p.scrollTo('Submit');
  await p.replace('2000', String(budget), { at: 'Rs.', exact: true, chars: 8 }); // field shows its value only once focused
  await p.shot('post-form');
  await p.tap('Submit', { exact: true, wait: 2500 });
}

async function openAppt(d, name) {
  await d.reload();
  await d.tap('Appointments', { exact: true, wait: 1500 });
  await d.tap(name, { wait: 1500 });
  await d.scrollTo('Session End');
}

async function doctorSchedulesVisit(d) {
  await d.waitFor('Appointment form');
  await d.scrollTo('Choose date & time');
  await d.tap('Choose date & time', { wait: 1000 });
  await d.tap('OK', { exact: true, wait: 1000 }); // date picker: today
  await d.tap('OK', { exact: true, wait: 1000 }); // time picker default
  await d.scrollTo('Submit details');
  await d.tap('Submit details', { wait: 2500 });
}

try {
  // ───────────── 1. Doctor registers ─────────────
  step('Doctor signs up with phone OTP and registers (CNIC, degree, service area, payout)');
  doctor = await openAs(browser, 'doctor');
  await doctor.shot('landing');
  // Language switch: Urdu shows only Urdu (right-to-left); English shows only English.
  await doctor.tap('اردو', { exact: true, wait: 1500 });
  await doctor.waitFor('میں فزیوتھراپسٹ ہوں');
  check(!(await doctor.has('I am a physiotherapist', 800)), 'Urdu mode shows Urdu only');
  await doctor.shot('landing-urdu');
  await doctor.tap('English', { exact: true, wait: 1500 });
  await doctor.waitFor('I am a physiotherapist');
  check(!(await doctor.has('میں فزیوتھراپسٹ ہوں', 800)), 'English mode shows English only');
  await phoneLogin(doctor, 'I am a physiotherapist', '03101111111');
  await doctor.waitFor('Physiotherapist registration');
  await doctor.fill('Full name (as on CNIC)', 'Dr Sara Ahmed');
  await doctor.fill('CNIC number', '3520212345671');
  await doctor.upload('CNIC front', IMG.front);
  await doctor.upload('CNIC back', IMG.back);
  await doctor.shot('register-identity');
  await doctor.scrollTo('Degree certificate');
  await doctor.upload('Degree certificate', IMG.degree);
  await doctor.fill('License / council registration no.', 'PPTA-4471');
  await doctor.scrollTo('Years of experience');
  await doctor.fill('Years of experience', '6');
  await doctor.scrollTo('City');
  await doctor.pick('City', 'Lahore', 'District: Lahore', { openerOpts: { top: true } });
  await doctor.scrollTo('Search area to add');
  await doctor.pick('Search area to add', 'DHA Phase 5', 'DHA Phase 5', { resultOpts: { role: 'button', exact: true } });
  await doctor.pick('Search area to add', 'Gulberg III', 'Gulberg III', { resultOpts: { role: 'button', exact: true } });
  await doctor.shot('register-area');
  await doctor.scrollTo('Account title');
  await doctor.fill('Account / mobile number', '03101111111');
  await doctor.fill('Account title', 'Sara Ahmed');
  await doctor.scrollTo('I confirm my documents');
  await doctor.tap('I confirm my documents');
  await doctor.scrollTo('Submit for verification');
  await doctor.tap('Submit for verification', { wait: 4000 });
  await doctor.waitFor('under review');
  await doctor.shot('under-review');
  const dp = await q1(`select verification_status::text v from doctor_profiles`);
  check(dp.v === 'PENDING', 'doctor saved as PENDING');

  // ───────────── 2. Ops verifies the doctor ─────────────
  step('Ops logs in and approves the doctor');
  admin = await openAs(browser, 'ops');
  await admin.scrollTo('Operations staff login');
  await admin.tap('Operations staff login');
  await admin.fill('Email', 'admin@humdard.local');
  await admin.fill('Password', process.env.ADMIN_PASSWORD || 'admin123');
  await admin.tap('Log in', { exact: true, wait: 3000 });
  await admin.waitFor('Hum-Dard Operations');
  await admin.shot('overview');
  await admin.tap('Doctors', { exact: true, wait: 1500 });
  await admin.waitFor('Dr Sara Ahmed');
  await admin.shot('verification-queue');
  await admin.scrollTo('Approve');
  await admin.tap('Approve', { exact: true, wait: 2000 });
  check((await q1(`select verification_status::text v from doctor_profiles`)).v === 'APPROVED', 'doctor APPROVED');

  // ───────────── 3. Doctor tops up the wallet ─────────────
  step('Doctor enters the portal and requests a top-up');
  await doctor.tap('Check status', { wait: 3000 });
  await doctor.waitFor('No new leads');
  await doctor.shot('leads-empty');
  await doctor.tap('Wallet', { exact: true, wait: 1500 });
  await doctor.tap('Top up wallet', { wait: 1500 });
  await doctor.fill('Transaction ID (TID)', 'EP7788123');
  await doctor.scrollTo('Payment screenshot');
  await doctor.upload('Payment screenshot', IMG.receipt);
  await doctor.shot('topup-form');
  await doctor.scrollTo('Submit request');
  await doctor.tap('Submit request', { wait: 2500 });
  await doctor.waitFor('Awaiting approval');
  await doctor.shot('topup-pending');
  const tu = await q1(`select amount::int amount from topup_requests`);

  step(`Ops approves the Rs. ${tu.amount} top-up`);
  await admin.reload();
  await admin.tap('Top-ups', { exact: true, wait: 1500 });
  await admin.waitFor('EP7788123');
  await admin.shot('topup-queue');
  await admin.scrollTo('Approve');
  await admin.tap('Approve', { exact: true, wait: 2000 });
  let w = await wallet();
  check(w.a === tu.amount && w.h === 0, `wallet credited: Rs. ${tu.amount} available`);
  const start = w.a;

  // ───────────── 4. Patient posts a need ─────────────
  step('Patient verifies phone and posts: knee pain, Rs. 3,000 per session (fee slab Rs. 1,000)');
  patient = await openAs(browser, 'patient');
  await phoneLogin(patient, 'I need a physiotherapist', '03001111111');
  await patient.waitFor('Post your need');
  await patient.shot('home-empty');
  await postNeed(patient, { name: 'Ali Khan', tag: 'Knee / joint pain', condition: 'Knee pain after ACL surgery, need rehab',
    area: 'DHA Phase 5', budget: 3000, gender: 'Male', cnic: '3520111111111', medical: 'Diabetes and high blood pressure' });
  await patient.waitFor('Finding a physiotherapist');
  await patient.shot('request-posted');
  check((await q1(`select offered_rate::int r from patient_posts order by id desc limit 1`)).r === 3000, 'post saved with Rs. 3,000 budget');
  const saved = await q1(`select p.patient_gender g, p.medical_history m, i.cnic_number n, i.cnic_front_path path
                           from patient_posts p join patient_identity i on i.user_id = p.patient_id order by p.id desc limit 1`);
  check(saved.g === 'MALE' && saved.n === '3520111111111' && saved.path.includes('/') && saved.m === 'Diabetes and high blood pressure',
    'gender, CNIC number + photo and medical history saved');

  // ───────────── 5. Doctor accepts the lead ─────────────
  step('Doctor sees the lead, accepts it — fee goes on HOLD');
  await doctor.reload();
  await doctor.tap('Leads', { wait: 1500 }); // tab label may carry a new-lead count badge
  await doctor.waitFor('Knee pain after ACL');
  await doctor.shot('lead-feed');
  check(!(await doctor.has('3001111111', 500)), 'feed hides patient phone before acceptance');
  check((await doctor.has('Diabetes and high blood pressure', 1500)) && (await doctor.has('Male', 800)),
    'feed shows gender + medical history to the doctor');
  check(!(await doctor.has('3520111111111', 500)) && !(await doctor.has('35202', 300)), 'feed never shows the CNIC');
  await doctor.tap('Accept lead', { wait: 1200 });
  await doctor.shot('accept-confirm');
  await doctor.tap('Accept', { exact: true, wait: 3000 });
  w = await wallet();
  check(w.a === start - 1000 && w.h === 1000, 'Rs. 1,000 moved to HOLD');
  await doctor.shot('appointment-form');
  await doctorSchedulesVisit(doctor);
  await doctor.page.mouse.move(206, 450);
  await doctor.page.mouse.wheel({ deltaY: -3000 }); // the page is longer now (gender, medical history) — back to the top banner
  await sleep(500);
  await doctor.waitFor('Awaiting ops confirmation');
  await doctor.shot('awaiting-call');
  const appt = await q1(`select id, status::text status from appointments order by id desc limit 1`);
  check(appt.status === 'PENDING_CALL', 'appointment details submitted → PENDING_CALL');

  // ───────────── 6. Ops confirmation call ─────────────
  step('Ops marks the confirmation call done');
  await admin.reload();
  await admin.tap('Call queue', { exact: true, wait: 1500 });
  await admin.waitFor('Mark Call Confirmed');
  check(await admin.has('CNIC 3520111111111', 2500), 'ops sees the patient CNIC number on the call queue');
  check(await admin.has('Patient CNIC photo', 800), 'ops can open the CNIC photo');
  await admin.shot('call-queue');
  await admin.tap('Mark Call Confirmed', { wait: 2000 });
  check(await statusOf(appt.id) === 'CALL_CONFIRMED', 'CALL_CONFIRMED');

  // ───────────── 7. Arrival check ─────────────
  step('Visit time arrives → patient gets "Has your physiotherapist arrived?"');
  await patient.shot('tracker-confirmed');
  await visitTimeArrives(appt.id);
  await patient.waitFor('Has your physiotherapist arrived?', 20000);
  await patient.shot('arrival-prompt');
  await patient.tap('Yes', { exact: true, wait: 2500 });
  check(await statusOf(appt.id) === 'ARRIVED', 'patient tapped Yes → ARRIVED');

  // ───────────── 8. Session end + completion ─────────────
  step('Doctor taps "Session End" → patient confirms → SETTLED');
  await openAppt(doctor, 'Ali Khan');
  await doctor.tap('Session End', { exact: true, wait: 1200 });
  await doctor.tap('End session', { exact: true, wait: 2500 });
  await doctor.waitFor('Waiting for the patient');
  await doctor.shot('session-ended');
  await patient.waitFor('Was your session completed satisfactorily?', 20000);
  await patient.shot('completion-prompt');
  await patient.tap('Yes', { exact: true, wait: 2500 });
  await patient.shot('completed');
  w = await wallet();
  check(await statusOf(appt.id) === 'SETTLED', 'SETTLED');
  check(w.a === start - 1000 && w.h === 0, 'held Rs. 1,000 deducted as platform revenue');

  await doctor.reload();
  await doctor.tap('Wallet', { exact: true, wait: 2000 });
  await doctor.waitFor('Lead fee charged');
  await doctor.shot('wallet-ledger');

  // ───────────── 9. Repeat session is free ─────────────
  step('Doctor books a repeat session with the same patient — Rs. 0 platform fee');
  await doctor.tap('My patients (repeat sessions)', { wait: 1500 });
  await doctor.waitFor('Ali Khan');
  await doctor.shot('my-patients');
  await doctor.tap('Book', { exact: true, wait: 1000 });
  await doctor.tap('OK', { exact: true, wait: 1000 });
  await doctor.tap('OK', { exact: true, wait: 1000 });
  await doctor.shot('repeat-rate');
  await doctor.type('3000');
  await doctor.tap('Book', { exact: true, index: 0, wait: 3000 });
  const rep = await q1(`select session_number, lead_fee::int fee from appointments order by id desc limit 1`);
  check(rep.session_number === 2 && rep.fee === 0, 'session #2 booked with no platform fee');
  check((await wallet()).a === start - 1000, 'wallet untouched by repeat booking');

  // ───────────── 9b. Server-side safety rules ─────────────
  step('Server rejects incomplete patient requests; doctors cannot read CNIC data');
  const pat = await q1(`select id from profiles where phone = '923001111111'`);
  const area = await q1(`select a.id, a.city_id from areas a join cities c on c.id = a.city_id where c.name = 'Lahore' and a.name = 'DHA Phase 5'`);
  const asUser = async (uid, sql, params = []) => {
    await db.query('begin');
    try {
      await db.query(`select set_config('request.jwt.claims', $1, true)`, [JSON.stringify({ sub: uid, role: 'authenticated' })]);
      await db.query('set local role authenticated');
      return { rows: (await db.query(sql, params)).rows };
    } catch (e) { return { err: e.message }; } finally { await db.query('rollback'); }
  };
  const noAddress = await asUser(pat.id, `select public.create_post('Ali Khan', $1, $2, null, null, 'House 1', 'Knee pain test', 'KNEE', 'EVENING', null, 2000, 'MALE', null, null, null)`, [area.city_id, area.id]);
  check(noAddress.err === 'ADDRESS_REQUIRED', 'home address is mandatory (too short → rejected)');
  const doc = await q1(`select user_id from doctor_profiles limit 1`);
  const noGender = await asUser(pat.id, `select public.create_post('Ali Khan', $1, $2, null, null, 'House 45, Street 7, Block K', 'Knee pain test', 'KNEE', 'EVENING', null, 2000, 'ROBOT', null, null, null)`, [area.city_id, area.id]);
  check(noGender.err === 'GENDER_REQUIRED', 'invalid gender rejected');
  const badCnic = await asUser(pat.id, `select public.create_post('Ali Khan', $1, $2, null, null, 'House 45, Street 7, Block K', 'Knee pain test', 'KNEE', 'EVENING', null, 2000, 'MALE', '12345', null, null)`, [area.city_id, area.id]);
  check(badCnic.err === 'CNIC_INVALID', 'CNIC must be 13 digits');
  const foreign = await asUser(pat.id, `select public.create_post('Ali Khan', $1, $2, null, null, 'House 45, Street 7, Block K', 'Knee pain test', 'KNEE', 'EVENING', null, 2000, 'MALE', '3520111111111', 'someone-else/cnic.png', null)`, [area.city_id, area.id]);
  check(foreign.err === 'INVALID_FILE', "another user's file path is rejected");
  const seen = await asUser(doc.user_id, `select count(*)::int n from public.patient_identity`);
  check(seen.rows?.[0]?.n === 0, 'a doctor cannot read patient CNIC data (row-level security)');
  const myId = await asUser(pat.id, `select public.my_identity() j`);
  check(myId.rows?.[0]?.j?.cnic_last4 === '1111' && !JSON.stringify(myId.rows[0].j).includes('3520111111111'), 'patient sees only the last 4 CNIC digits');

  // ───────────── 10. Dispute → refund ─────────────
  step('Second patient reports an issue → ops refunds the doctor');
  patient2 = await openAs(browser, 'patient2');
  await phoneLogin(patient2, 'I need a physiotherapist', '03002222222');
  await patient2.waitFor('Post your need');
  await postNeed(patient2, { name: 'Bilal Raza', tag: 'Back / neck pain', condition: 'Lower back pain, sitting job',
    area: 'Gulberg III', budget: 1200, gender: 'Female', cnic: '3520222222222' });
  await doctor.reload();
  await doctor.tap('Leads', { wait: 1500 }); // tab label may carry a new-lead count badge
  await doctor.waitFor('Lower back pain, sitting job');
  await doctor.tap('Accept lead', { wait: 1200 });
  await doctor.tap('Accept', { exact: true, wait: 3000 });
  w = await wallet();
  check(w.h === 350, 'Rs. 1,200 budget → Rs. 350 held');
  await doctorSchedulesVisit(doctor);
  const appt2 = await q1(`select id from appointments order by id desc limit 1`);
  await admin.reload();
  await admin.tap('Call queue', { exact: true, wait: 1500 });
  await admin.tap('Mark Call Confirmed', { wait: 2000 });
  await visitTimeArrives(appt2.id);
  await patient2.waitFor('Has your physiotherapist arrived?', 20000);
  await patient2.tap('Yes', { exact: true, wait: 2500 });
  await openAppt(doctor, 'Bilal Raza');
  await doctor.tap('Session End', { exact: true, wait: 1200 });
  await doctor.tap('End session', { exact: true, wait: 2500 });
  await patient2.waitFor('Was your session completed satisfactorily?', 20000);
  await patient2.tap('Report issue', { wait: 1500 });
  await patient2.tap('Physio did not come', { wait: 500 });
  await patient2.fill('Tell us what happened', 'Doctor left after 10 minutes');
  await patient2.shot('report-issue');
  await patient2.tap('Submit', { exact: true, wait: 2500 });
  check(await statusOf(appt2.id) === 'DISPUTED', 'patient report → DISPUTED');
  await admin.reload();
  await admin.tap('Disputed sessions', { wait: 1500 }); // overview tile → Disputes tab
  await admin.waitFor('Resolve: refund doctor');
  await admin.shot('dispute-queue');
  await admin.tap('Resolve: refund doctor', { wait: 1200 });
  await admin.type('Verified with patient: no-show');
  await admin.tap('OK', { exact: true, wait: 2500 });
  w = await wallet();
  check(await statusOf(appt2.id) === 'REFUNDED', 'admin refund → REFUNDED');
  check(w.a === start - 1000 && w.h === 0, 'Rs. 350 returned to doctor wallet');


  // ───────────── 9. Login protection, WhatsApp link and backups (admin Settings) ─────────────
  step('Settings tab: WhatsApp link, login lock, backup');
  await admin.tap('Settings', { exact: true, wait: 2000 });
  check(await admin.has('WhatsApp login codes', 4000), 'admin Settings shows the WhatsApp link card');
  check(await admin.has('Link WhatsApp', 1500), 'admin can start linking a WhatsApp number');
  const GW = 'http://localhost:54321', KEY = fs.readFileSync(fileURLToPath(new URL('../local/.data/anon-key.txt', import.meta.url)), 'utf8').trim();
  const verify = async (code) => (await fetch(GW + '/auth/v1/verify', { method: 'POST', headers: { apikey: KEY, 'content-type': 'application/json' },
    body: JSON.stringify({ phone: '+923009990001', token: code, type: 'sms' }) })).json();
  const tries = [];
  for (let i = 0; i < 6; i++) tries.push((await verify('000000')).msg);
  check(tries[0] === 'OTP_INVALID:4' && tries[3] === 'OTP_INVALID:1', 'wrong codes count down (4, 3, 2, 1 tries left)');
  check(tries[4] === 'OTP_LOCKED:360' && tries[5] === 'OTP_LOCKED:360', '5th wrong code locks the number for 6 hours');
  const lockedReq = await (await fetch(GW + '/auth/v1/otp', { method: 'POST', headers: { apikey: KEY, 'content-type': 'application/json' }, body: JSON.stringify({ phone: '+923009990001' }) })).json();
  check(lockedReq.msg === 'OTP_LOCKED:360', 'a locked number cannot request a new code either');
  await admin.reload();
  await admin.tap('Settings', { exact: true, wait: 2000 });
  check(await admin.has('923009990001', 4000), 'admin sees the locked number');
  await admin.tap('Unlock', { exact: true, wait: 1500 });
  check(!(await admin.has('923009990001', 2500)), 'admin can unlock it');
  await admin.tap('Create backup now', { wait: 8000 });
  check(await admin.has('humdard-', 4000) && await admin.has('Download pending', 2000), 'backup created and flagged as waiting to be downloaded');
  const bad = await fetch(GW + '/admin/v1/status', { headers: { authorization: 'Bearer ' + KEY } });
  check(bad.status === 403, 'backup / WhatsApp API is admin-only');
  await admin.tap('Overview', { exact: true, wait: 1500 });
  await admin.shot('overview-after');

  console.log(`\n✅ ALL ${passed} CHECKS PASSED`);
} catch (e) {
  console.error('\n❌', e.message);
  for (const d of [doctor, admin, patient, patient2]) if (d) await d.shot('FAILED').catch(() => {});
  process.exitCode = 1;
} finally {
  await browser.close();
  await db.end();
}
