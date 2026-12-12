import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const e = process.env;

// Hosting panels often just drop a .env file next to the code: load it (real env vars win).
for (const f of [path.join(ROOT, '.env'), path.join(ROOT, 'local', '.env')]) {
  if (!fs.existsSync(f)) continue;
  for (const line of fs.readFileSync(f, 'utf8').split(/\r?\n/)) {
    const m = line.match(/^\s*([A-Za-z0-9_]+)\s*=\s*(.*?)\s*$/);
    if (m && e[m[1]] === undefined) e[m[1]] = m[2].replace(/^["']|["']$/g, '');
  }
}

/** Production secrets: from env, else generated once and kept in the data dir (never in git). */
function persistentSecret(dir, file, bytes) {
  const p = path.join(dir, file);
  if (!fs.existsSync(p)) {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(p, crypto.randomBytes(bytes).toString('base64url'), { mode: 0o600 });
  }
  return fs.readFileSync(p, 'utf8').trim();
}

const TOOLS = e.HUMDARD_TOOLS || path.resolve(ROOT, '..', 'tools');
/** Defaults = local Windows dev stack. On a server everything comes from environment variables. */
const DATA = e.HUMDARD_DATA_DIR || path.join(ROOT, 'local', '.data');
// PORT set → production single-port mode: API + realtime + web app on one port (behind an HTTPS proxy).
const single = !!e.PORT;
const gatewayPort = Number(e.PORT || 54321);

function otpMode() {
  const v = e.HUMDARD_OTP;
  if (v === 'whatsapp') return 'whatsapp';
  if (v === 'random') return 'random';
  if (/^\d{6}$/.test(v || '')) return 'fixed';
  return single ? 'whatsapp' : 'fixed';
}

export const DEV_JWT_SECRET = 'humdard-local-dev-jwt-secret-not-for-production-0001';

export const cfg = {
  tools: TOOLS,
  dataPath: DATA,
  pgBin: e.PG_BIN || path.join(TOOLS, 'pg17', 'pgsql', 'bin'),
  postgrestExe: e.POSTGREST_BIN || path.join(TOOLS, 'postgrest', 'postgrest.exe'),
  flutter: path.join(TOOLS, 'flutter', 'bin', process.platform === 'win32' ? 'flutter.bat' : 'flutter'),
  dataDir: path.join(DATA, 'pg'),
  storageDir: path.join(DATA, 'storage'),
  webRoot: e.WEB_ROOT || path.join(ROOT, 'local', '.web'), // website at /, Flutter app at /app/
  downloadDir: e.DOWNLOAD_DIR || path.join(ROOT, 'deploy', 'download'), // APK for the website's download link
  pgPort: Number(e.PG_PORT || 54322),
  postgrestPort: Number(e.POSTGREST_PORT || 54330),
  gatewayPort,
  singlePort: single,
  webPort: single ? gatewayPort : 3000,
  get dbUrl() { return `postgres://postgres@127.0.0.1:${this.pgPort}/postgres`; },
  publicUrl: e.PUBLIC_URL || `http://localhost:${gatewayPort}`,
  // Signs user sessions. Local dev uses a fixed one; a server generates its own on first boot.
  jwtSecret: e.HUMDARD_JWT_SECRET || (single ? persistentSecret(DATA, 'jwt-secret', 48) : DEV_JWT_SECRET),
  // How login codes are delivered. Server: 'whatsapp' = random code sent from the WhatsApp number the admin linked
  // (Admin → Settings). Local dev: a fixed demo code (123456). Override with HUMDARD_OTP=whatsapp | random | <6 digits>.
  otpMode: otpMode(),
  get fixedOtp() { return /^\d{6}$/.test(e.HUMDARD_OTP || '') ? e.HUMDARD_OTP : (otpMode() === 'fixed' ? '123456' : null); },
  otpFallbackUrl: e.HUMDARD_OTP_FALLBACK_URL || '',
  otpFallbackSecret: e.HUMDARD_OTP_FALLBACK_SECRET || '',
  backupKey: e.HUMDARD_BACKUP_KEY || '',
  autoBackup: single || e.AUTO_BACKUP === '1',
  adminEmail: e.ADMIN_EMAIL || 'admin@humdard.local',
  // Ops password: env, else generated on a server's first boot (read it: cat <data>/admin-password.txt).
  adminPassword: e.ADMIN_PASSWORD || (single ? persistentSecret(DATA, 'admin-password.txt', 12) : null),
  jobIntervalMs: 60_000,
};

/** Production is deliberately fail-closed. Local/demo credentials and fixed OTPs are never accepted in single-port mode. */
export function validateProductionConfig() {
  if (!cfg.singlePort) return;
  const failures = [];
  if (!/^https:\/\//i.test(cfg.publicUrl)) failures.push('PUBLIC_URL must use HTTPS');
  if (!e.ADMIN_EMAIL || e.ADMIN_EMAIL.endsWith('.local')) failures.push('ADMIN_EMAIL must be explicitly configured');
  if (e.HUMDARD_OTP !== 'whatsapp') failures.push('HUMDARD_OTP must be whatsapp in production');
  if (cfg.otpFallbackUrl && !cfg.otpFallbackSecret) failures.push('HUMDARD_OTP_FALLBACK_SECRET is required with HUMDARD_OTP_FALLBACK_URL');
  if (!/^[A-Za-z0-9+/=_-]{43,}$/.test(cfg.backupKey)) failures.push('HUMDARD_BACKUP_KEY must be a 32-byte base64 key');
  if (failures.length) throw new Error(`Production configuration rejected: ${failures.join('; ')}`);
}
