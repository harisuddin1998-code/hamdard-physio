import { PGlite } from '@electric-sql/pglite';
import fs from 'node:fs';
import path from 'node:path';

const root = process.argv[2] || path.resolve('..', '..');
const db = new PGlite();
await db.exec(`
  create role anon nologin; create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key default gen_random_uuid(), phone text, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create schema cron;
  create function cron.schedule(text,text,text) returns bigint language sql as $$ select 1::bigint $$;
  create function cron.unschedule(text) returns void language sql as $$ select null::void $$;
  create schema storage;
  create table storage.buckets (id text primary key, name text, public boolean default false, file_size_limit bigint, allowed_mime_types text[]);
  create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
  create function storage.foldername(text) returns text[] language sql immutable as $$ select string_to_array($1,'/') $$;
`);
for (const f of [
  '20261205000001_schema.sql', '20261205000002_functions.sql', '20261205000003_rls.sql',
  '20261209000005_patient_safety.sql',
  '20261212000006_phase0_security.sql', '20261213000007_multispecialty_foundation.sql',
  '20261214000008_specialty_booking_enablement.sql', '20261214000009_mbbs_general_physician_enablement.sql',
  '20261215000010_v2_category_safety.sql', '20261216000011_credential_verification_center.sql',
  '20261217000012_credential_operational_readiness.sql'
]) await db.exec(fs.readFileSync(path.join(root, 'supabase/migrations', f), 'utf8'));
await db.exec(fs.readFileSync(path.join(root, 'supabase/seed.sql'), 'utf8'));
const one = async (sql, p=[]) => (await db.query(sql,p)).rows[0];
const ok = (v, msg) => { if (!v) throw new Error(`FAIL: ${msg}`); console.log(`✓ ${msg}`); };
ok((await one(`select count(*)::int n from credential_requirements`)).n >= 10, 'category credential requirements seeded');
ok((await one(`select count(*)::int n from information_schema.columns where table_name='professional_credentials' and column_name in ('issuing_authority','verification_portal_url','reviewer_notes')`)).n === 3, 'credential evidence columns present');
ok((await one(`select count(*)::int n from pg_proc where proname in ('submit_professional_credential','admin_review_professional_credential','enqueue_credential_expiry_reminders')`)).n === 3, 'credential RPCs present');
ok((await one(`select count(*)::int n from pg_proc where proname='professional_eligible'`)).n === 1, 'booking eligibility guard present');
ok((await one(`select count(*)::int n from information_schema.tables where table_name in ('credential_audit_events','regulatory_compliance_records','credential_expiry_reminders','clinical_reviewers')`)).n === 4, 'audit/compliance/expiry/reviewer tables present');
const categories = ['general-physicians','specialist-doctors','registered-nurses','physiotherapists','psychiatrists','clinical-psychologists','caregivers','diagnostic-laboratories'];
const required = await db.query(`select c.slug, count(*)::int as n
  from credential_requirements r join professional_categories c on c.id=r.category_id
  where c.slug = any($1) and r.is_required group by c.slug`, [categories]);
ok(required.rows.length === categories.length && required.rows.every((r) => r.n > 0), 'category-specific requirements cover all requested professions');
ok((await one(`select count(*)::int n from pg_proc where proname='admin_grant_clinical_reviewer'`)).n === 1, 'clinical reviewer grant RPC present');
ok((await one(`select count(*)::int n from pg_proc where proname='admin_credential_checklist'`)).n === 1, 'mandatory reviewer checklist RPC present');
ok((await one(`select count(*)::int n from pg_proc where proname='professional_verified_badge'`)).n === 1, 'public verified badge RPC present');
ok((await one(`select count(*)::int n from pg_indexes where indexname='professional_registration_authority_number_idx'`)).n === 1, 'duplicate registration protection index present');
ok((await one(`select count(*)::int n from pg_constraint where conname='professional_credentials_verification_status_check' and pg_get_constraintdef(oid) like '%SUSPENDED%'`)).n === 1, 'suspended/expired/rejected status constraint present');
const guard = await one(`select pg_get_functiondef(oid) def from pg_proc where proname='professional_eligible' limit 1`);
ok(/VERIFIED/.test(guard.def) && /expires_at/.test(guard.def), 'booking guard requires verified, non-expired credentials');
console.log('credential migration smoke: PASS');
