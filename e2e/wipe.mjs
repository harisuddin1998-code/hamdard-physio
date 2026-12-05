// Wipe all transactional data (keeps cities, areas and the ops admin) so flow.mjs can rerun on a running stack.
import pg from 'pg';
const db = new pg.Client({ connectionString: process.env.DB_URL || 'postgres://postgres@127.0.0.1:54322/postgres' });
await db.connect();
await db.query(`
  truncate disputes, ops_flags, patient_alerts, appointment_status_history, doctor_patient_links,
           wallet_transactions, appointments, patient_posts, topup_requests, wallets,
           doctor_areas, doctor_profiles restart identity cascade;
  delete from storage.objects;
  delete from auth.refresh_tokens;
  delete from public.profiles where role <> 'ADMIN';
  delete from auth.users where id not in (select id from public.profiles);
`);
console.log('wiped');
await db.end();
