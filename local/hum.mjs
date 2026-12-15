// Hum-Dard local stack CLI.   node hum.mjs <setup|start|stop|reset|build-web|build-apk URL|build-deploy>
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import pg from 'pg';
import { cfg, ROOT, validateProductionConfig } from './config.mjs';
import { PUBLIC_ANON_KEY, startGateway } from './gateway.mjs';

const exe = (n) => path.join(cfg.pgBin, process.platform === 'win32' ? `${n}.exe` : n);
const env = { ...process.env, PATH: `${cfg.pgBin}${path.delimiter}${process.env.PATH}` };
const pgLog = path.join(cfg.dataPath, 'postgres.log');
// Postgres refuses to run as root (typical in containers) → run its tools as the "postgres" OS user.
const asRoot = process.getuid?.() === 0;
const pgCmd = (n, args) => (asRoot ? ['runuser', ['-u', 'postgres', '--', exe(n), ...args]] : [exe(n), args]);
const runPg = (n, args, opts) => run(...pgCmd(n, args), opts);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function run(cmd, args, opts = {}) {
  const r = spawnSync(cmd, args, { stdio: 'inherit', env, ...opts });
  if (r.status !== 0) throw new Error(`${path.basename(cmd)} failed (exit ${r.status})`);
}

// Fixed claims → the anon key is identical on every run, so the web build never goes stale.
const anonKey = () => PUBLIC_ANON_KEY; // same public key in every build; the server maps it (see gateway.mjs)

function pgRunning() {
  return spawnSync(...pgCmd('pg_ctl', ['-D', cfg.dataDir, 'status']), { env }).status === 0;
}

async function startPostgres() {
  fs.mkdirSync(cfg.dataPath, { recursive: true });
  if (!fs.existsSync(cfg.pgBin)) throw new Error(`PostgreSQL binaries not found at ${cfg.pgBin}`);
  if (!fs.existsSync(path.join(cfg.dataDir, 'PG_VERSION'))) {
    console.log('• Creating database cluster…');
    fs.mkdirSync(cfg.dataDir, { recursive: true });
    if (asRoot) run('chown', ['-R', 'postgres:postgres', cfg.dataDir]);
    runPg('initdb', ['-D', cfg.dataDir, '-U', 'postgres', '-A', 'trust', '-E', 'UTF8', '--locale=C'], { stdio: 'ignore' });
  }
  if (!pgRunning()) {
    console.log(`• Starting PostgreSQL on :${cfg.pgPort}`);
    if (asRoot) { fs.writeFileSync(pgLog, ''); run('chown', ['postgres:postgres', pgLog]); }
    runPg('pg_ctl', ['-D', cfg.dataDir, '-o', `-p ${cfg.pgPort} -c listen_addresses=127.0.0.1`, '-l', pgLog, '-w', 'start'],
      { stdio: 'ignore' });
  }
}

async function migrate() {
  const c = new pg.Client({ connectionString: cfg.dbUrl });
  await c.connect();
  try {
    const done = (await c.query(`select to_regclass('public.profiles') is not null as ok`)).rows[0].ok;
    if (done) {
      console.log('• Database already migrated');
      // These migrations are idempotent, so existing databases (local and live) receive them on every start.
  for (const f of ['20261208000004_pakistan_locations.sql', '20261209000005_patient_safety.sql', '20261212000006_phase0_security.sql', '20261213000007_multispecialty_foundation.sql', '20261214000008_specialty_booking_enablement.sql', '20261214000009_mbbs_general_physician_enablement.sql', '20261215000010_v2_category_safety.sql', '20261216000011_credential_verification_center.sql', '20261217000012_credential_operational_readiness.sql']) {
        await c.query(fs.readFileSync(path.join(ROOT, 'supabase/migrations', f), 'utf8'));
      }
    }
    else await applyMigrations(c);
    if (cfg.adminPassword) {
      // production: ops login comes from ADMIN_EMAIL / ADMIN_PASSWORD (env), re-applied on every start
      await c.query(`update auth.users set email = $1, encrypted_password = crypt($2, gen_salt('bf'))
                     where id = (select id from public.profiles where role = 'ADMIN' order by created_at limit 1)`,
        [cfg.adminEmail, cfg.adminPassword]);
      await c.query(`update public.profiles set email = $1
                     where id = (select id from public.profiles where role = 'ADMIN' order by created_at limit 1)`, [cfg.adminEmail]);
      console.log(`• Ops login set for ${cfg.adminEmail}`);
    }
  } finally {
    await c.end();
  }
}

async function applyMigrations(c) {
  {
    const mig = path.join(ROOT, 'supabase', 'migrations');
    const files = [
      path.join(ROOT, 'local', 'sql', '00_bootstrap.sql'),
      ...fs.readdirSync(mig).filter((f) => f.endsWith('.sql')).sort().map((f) => path.join(mig, f)),
      path.join(ROOT, 'supabase', 'seed.sql'),
      path.join(ROOT, 'local', 'sql', '90_local_after.sql'),
    ];
    for (const f of files) {
      let sql = fs.readFileSync(f, 'utf8');
      // pg_cron is not available in the portable Windows build; the gateway runs the same job every minute.
      if (f.endsWith('_platform.sql')) sql = sql.split('-- ───────────── Scheduler')[0];
      process.stdout.write(`• Applying ${path.relative(ROOT, f)} … `);
      await c.query(sql);
      console.log('ok');
    }
  }
}

function waitHttp(port, tries = 60) {
  return new Promise((ok, fail) => {
    const attempt = (n) => http.get({ host: '127.0.0.1', port, path: '/' }, (r) => { r.resume(); ok(); })
      .on('error', () => (n > 0 ? setTimeout(() => attempt(n - 1), 500) : fail(new Error(`port ${port} not ready`))));
    attempt(tries);
  });
}

async function start() {
  validateProductionConfig();
  await startPostgres();
  await migrate();

  const conf = path.join(cfg.dataPath, 'postgrest.conf');
  fs.writeFileSync(conf, [
    `db-uri = "postgres://authenticator:authenticator-local@127.0.0.1:${cfg.pgPort}/postgres"`,
    'db-schemas = "public"',
    'db-anon-role = "anon"',
    `jwt-secret = "${cfg.jwtSecret}"`,
    `server-host = "127.0.0.1"`,
    `server-port = ${cfg.postgrestPort}`,
    'log-level = "warn"',
  ].join('\n'));
  console.log(`• Starting PostgREST on :${cfg.postgrestPort}`);
  const pgrst = spawn(cfg.postgrestExe, [conf], { env, stdio: ['ignore', 'inherit', 'inherit'] });
  pgrst.on('exit', (code) => { console.error(`PostgREST exited (${code})`); process.exit(1); });
  await waitHttp(cfg.postgrestPort);

  await startGateway();
  fs.writeFileSync(path.join(cfg.dataPath, 'anon-key.txt'), anonKey());
  if (cfg.singlePort) console.log(`Hum-Dard running on :${cfg.gatewayPort} (${cfg.publicUrl}) — app, API and realtime on one port`);
  else console.log(`
  ┌──────────────────────────────────────────────────────────────┐
  │  Hum-Dard local stack is running                              │
  │  App (web)      http://localhost:${cfg.webPort}                         │
  │  API            ${cfg.publicUrl}                        │
  │  Phone login    any 03xx number · OTP 123456                  │
  │  Ops login      admin@humdard.local / admin123                │
  │  Ctrl+C to stop                                               │
  └──────────────────────────────────────────────────────────────┘`);

  const shutdown = () => {
    pgrst.kill();
    spawnSync(...pgCmd('pg_ctl', ['-D', cfg.dataDir, '-m', 'fast', 'stop']), { env, stdio: 'ignore' });
    process.exit(0);
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

function buildWeb() {
  const appDir = path.join(ROOT, 'app');
  const opts = { cwd: appDir, stdio: 'inherit', env, shell: process.platform === 'win32' };
  if (!fs.existsSync(path.join(appDir, 'web'))) {
    run(cfg.flutter, ['create', '.', '--platforms=web,android', '--project-name', 'humdard'], opts);
  }
  run(cfg.flutter, ['pub', 'get'], opts);
  const out = path.resolve(cfg.webRoot);
  fs.rmSync(out, { recursive: true, force: true });
  run(cfg.flutter, ['build', 'web', process.env.WEB_MODE || '--release', // WEB_MODE=--profile keeps readable stack traces
    '--base-href', '/app/', '--output', path.join(out, 'app'),
    `--dart-define=SUPABASE_URL=${cfg.publicUrl}`, `--dart-define=SUPABASE_ANON_KEY=${anonKey()}`], opts);
  copySite(out);
}

/** The public website (site/) is served at "/", the Flutter app at "/app/". */
function copySite(out) {
  fs.cpSync(path.join(ROOT, 'site'), out, { recursive: true });
  console.log(`Website + app ready in ${out}`);
}

/** Release APK. The phone can't reach "localhost", so pass the PC's address: node hum.mjs build-apk http://192.168.x.x:54321 */
function buildApk(apiUrl) {
  if (!apiUrl || apiUrl.includes('localhost')) throw new Error('usage: node hum.mjs build-apk http://<PC-IP>:54321');
  const appDir = path.join(ROOT, 'app');
  const opts = { cwd: appDir, stdio: 'inherit', env, shell: process.platform === 'win32' };
  run(cfg.flutter, ['pub', 'get'], opts);
  run(cfg.flutter, ['build', 'apk', '--release',
    `--dart-define=SUPABASE_URL=${apiUrl}`, `--dart-define=SUPABASE_ANON_KEY=${anonKey()}`], opts);
  const out = path.join(ROOT, 'humdard.apk');
  fs.copyFileSync(path.join(appDir, 'build', 'app', 'outputs', 'flutter-apk', 'app-release.apk'), out);
  // also served by the website at /download/humdard.apk
  fs.mkdirSync(path.join(ROOT, 'deploy', 'download'), { recursive: true });
  fs.copyFileSync(out, path.join(ROOT, 'deploy', 'download', 'humdard.apk'));
  console.log(`APK ready: ${out}`);
}

/** Build separate audience APKs with distinct Android application IDs and entry points. */
function buildApks(apiUrl) {
  if (!apiUrl || apiUrl.includes('localhost')) throw new Error('usage: node hum.mjs build-apks https://humdard.originssolutions.com');
  const appDir = path.join(ROOT, 'app');
  const opts = { cwd: appDir, stdio: 'inherit', env, shell: process.platform === 'win32' };
  run(cfg.flutter, ['pub', 'get'], opts);
  const outputs = [
    ['patient', 'patient', 'humdard-patient.apk'],
    ['professional', 'professional', 'humdard-professional.apk'],
  ];
  fs.mkdirSync(path.join(ROOT, 'deploy', 'download'), { recursive: true });
  for (const [flavor, variant, name] of outputs) {
    run(cfg.flutter, ['build', 'apk', '--release', '--flavor', flavor,
      `--dart-define=APP_VARIANT=${variant}`, `--dart-define=SUPABASE_URL=${apiUrl}`, `--dart-define=SUPABASE_ANON_KEY=${anonKey()}`], opts);
    const built = path.join(appDir, 'build', 'app', 'outputs', 'flutter-apk', `app-${flavor}-release.apk`);
    fs.copyFileSync(built, path.join(ROOT, name));
    fs.copyFileSync(built, path.join(ROOT, 'deploy', 'download', name));
    console.log(`APK ready: ${name}`);
  }
  // Backwards-compatible generic link continues to download the patient app.
  fs.copyFileSync(path.join(ROOT, 'deploy', 'download', 'humdard-patient.apk'), path.join(ROOT, 'deploy', 'download', 'humdard.apk'));
}

/** Build for the server (deploy/web, committed): website at "/", app at "/app/". No URL baked in → the app
 *  talks to the host it is served from. */
function buildDeploy() {
  const appDir = path.join(ROOT, 'app');
  const opts = { cwd: appDir, stdio: 'inherit', env, shell: process.platform === 'win32' };
  run(cfg.flutter, ['pub', 'get'], opts);
  const out = path.join(ROOT, 'deploy', 'web');
  fs.rmSync(out, { recursive: true, force: true });
  run(cfg.flutter, ['build', 'web', '--release', '--base-href', '/app/', '--output', path.join(out, 'app'),
    `--dart-define=SUPABASE_ANON_KEY=${anonKey()}`], opts);
  copySite(out);
}

const cmd = process.argv[2];
try {
  if (cmd === 'setup') { await startPostgres(); await migrate(); console.log('Done. Run: npm start'); process.exit(0); }
  else if (cmd === 'start') await start();
  else if (cmd === 'stop') { run(exe('pg_ctl'), ['-D', cfg.dataDir, '-m', 'fast', 'stop']); }
  else if (cmd === 'reset') {
    if (pgRunning()) run(exe('pg_ctl'), ['-D', cfg.dataDir, '-m', 'fast', 'stop']);
    fs.rmSync(path.join(ROOT, 'local', '.data'), { recursive: true, force: true });
    console.log('Local data wiped. Run: npm run setup');
  } else if (cmd === 'build-web') buildWeb();
  else if (cmd === 'build-apk') buildApk(process.argv[3]);
  else if (cmd === 'build-apks') buildApks(process.argv[3]);
  else if (cmd === 'build-deploy') buildDeploy();
  else console.log('usage: node hum.mjs <setup|start|stop|reset|build-web|build-apk URL|build-apks URL|build-deploy>');
} catch (e) {
  console.error('✗', e.message);
  if (fs.existsSync(pgLog)) console.error(fs.readFileSync(pgLog, 'utf8').split('\n').slice(-15).join('\n'));
  process.exit(1);
}
