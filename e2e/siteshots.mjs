// Phone screenshots of the app for the website's mockups (site/assets/img/app-*.jpg), English and Urdu.
// Run after flow.mjs (it leaves an approved doctor with wallet balance and patient "Ali Khan" with a repeat session).
import path from 'node:path';
import pg from 'pg';
import { APP, launch, openAs, sleep } from './lib.mjs';

const OUT = path.resolve('..', 'site', 'assets', 'img');
const db = new pg.Client({ connectionString: process.env.DB_URL || 'postgres://postgres@127.0.0.1:54322/postgres' });
await db.connect();
const q1 = async (sql, p) => (await db.query(sql, p)).rows[0];
const b = await launch();

async function phone(d) {
  await d.page.setViewport({ width: 390, height: 844, deviceScaleFactor: 2 });
  await sleep(1500);
}
async function snap(d, name) {
  await sleep(900);
  const file = path.join(OUT, `${name}.jpg`);
  await d.page.screenshot({ path: file, type: 'jpeg', quality: 82 });
  console.log('📸', path.relative(process.cwd(), file));
}
async function setLang(d, l) {
  await d.page.evaluate((l) => localStorage.setItem('flutter.lang', JSON.stringify(l)), l);
  await d.page.reload({ waitUntil: 'load' }); // live polling never goes network-idle
  await sleep(3000);
}
async function login(d, role, phoneNo) {
  await d.tap(role);
  await d.fill('0300 1234567', phoneNo);
  await d.tap('Send code');
  await d.waitFor('Enter the 6-digit code');
  await d.type('123456');
  await sleep(3000);
}

async function ensurePost(phoneNo, { name, tag, condition, area, budget, gender = 'Female', cnic = '3520333333333', medical }) {
  if (await q1(`select 1 from patient_posts where condition_text = $1`, [condition])) return;
  const u = await openAs(b, `site-${phoneNo.slice(-4)}`);
  await login(u, 'I need a physiotherapist', phoneNo);
  await u.tap('Post your need', { wait: 1200 });
  await u.fill('e.g. Ayesha Khan', name);
  await u.tap(gender, { exact: true });
  await u.fill('35202-1234567-1', cnic);
  await u.scrollTo('CNIC photo (front)');
  await u.upload('CNIC photo (front)', path.resolve('fixtures', 'cnic_front.png'));
  await u.tap(tag);
  await u.fill('e.g. Lower back pain', condition);
  if (medical) {
    await u.tap('I have a medical condition', { wait: 800 });
    await u.fill('e.g. Diabetes', medical);
  }
  await u.scrollTo('Search city or district');
  await u.pick('Search city or district', 'Lahore', 'District: Lahore');
  await u.scrollTo('Search area or neighbourhood');
  await u.pick('Search area or neighbourhood', area, area, { resultOpts: { role: 'button', exact: true } });
  await u.scrollTo('e.g. House 12');
  await u.fill('e.g. House 12', 'House 9, Street 3');
  await u.scrollTo('Submit');
  await u.replace('2000', budget, { at: 'Rs.', exact: true, chars: 8 });
  await u.tap('Submit', { exact: true, wait: 2500 });
  await u.waitFor('Finding a physiotherapist');
}

try {
  // Landing
  const l = await openAs(b, 'site-landing');
  await phone(l);
  await snap(l, 'app-landing-en');
  await setLang(l, 'ur');
  await snap(l, 'app-landing-ur');

  // New requests for the doctor's lead feed (DHA Phase 5 and Gulberg III are the doctor's areas).
  await ensurePost('03003333333', { name: 'Fatima Noor', tag: 'Back / neck pain', condition: 'Lower back pain for 3 weeks, desk job',
    area: 'Gulberg III', budget: '2500' });
  await ensurePost('03004444444', { name: 'Rashid Mehmood', tag: 'Knee / joint pain', condition: 'Knee pain while climbing stairs',
    area: 'DHA Phase 5', budget: '2000', gender: 'Male', cnic: '3520444444444', medical: 'High blood pressure, on daily medication' });

  // Doctor: lead feed
  const d = await openAs(b, 'site-doctor');
  await login(d, 'I am a physiotherapist', '03101111111');
  await d.tap('Leads', { wait: 1500 });
  await d.waitFor('Lower back pain for 3 weeks');
  await d.waitFor('Knee pain while climbing stairs');
  await phone(d);
  await snap(d, 'app-doctor-en');
  await setLang(d, 'ur');
  await snap(d, 'app-doctor-ur');

  // Patient: a confirmed upcoming visit (the repeat session), tomorrow 5 pm.
  const appt = await q1(`select id from appointments where session_number = 2 order by id desc limit 1`);
  await db.query(`update appointments set status = 'CALL_CONFIRMED',
                  scheduled_at = date_trunc('day', now()) + interval '1 day 17 hours' where id = $1`, [appt.id]);
  const p = await openAs(b, 'site-patient');
  await login(p, 'I need a physiotherapist', '03001111111');
  await phone(p);
  await sleep(1500);
  await snap(p, 'app-patient-en');
  await p.tap('Dr Sara Ahmed', { wait: 3000 });
  await snap(p, 'app-tracker-en');
  await p.page.goto(`${APP}/?a11y=1#/`, { waitUntil: 'load' });
  await setLang(p, 'ur');
  await snap(p, 'app-patient-ur');
  await p.tap('Dr Sara Ahmed', { wait: 3000 });
  await snap(p, 'app-tracker-ur');
} catch (e) {
  console.error('❌', e.message);
  process.exitCode = 1;
} finally {
  await b.close();
  await db.end();
}
