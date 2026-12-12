// Hum-Dard local gateway: a Docker-free stand-in for the Supabase API surface the app uses.
//   /auth/v1/*      phone OTP + email/password sessions (HS256 JWTs PostgREST accepts)
//   /rest/v1/*      proxied to PostgREST (same engine Supabase uses)
//   /storage/v1/*   private file upload + signed URLs (same access rules as the storage policies)
//   /realtime/v1/*  minimal Phoenix websocket that pushes appointment/alert changes (pg LISTEN/NOTIFY)
// plus the 5-minute scheduler (pg_cron equivalent) and a static server for the Flutter web build.
import http from 'node:http';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import pg from 'pg';
import { WebSocketServer } from 'ws';
import { cfg, DEV_JWT_SECRET } from './config.mjs';
import { waStart, waResume, waLogout, waStatus, waReady, waSend, waNotifySelf } from './whatsapp.mjs';
import { sendOtpFallback } from './otp_delivery.mjs';
import { createBackup, backupStatus, backupPath, markDownloaded, backupTick, isBackupName } from './backup.mjs';

const db = new pg.Pool({ connectionString: cfg.dbUrl, max: 8 });
const STORAGE_DIR = cfg.storageDir;
fs.mkdirSync(STORAGE_DIR, { recursive: true });

// ───────────────────────── JWT ─────────────────────────
const b64u = (b) => Buffer.from(b).toString('base64url');
function signWith(secret, claims) {
  const head = b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const body = b64u(JSON.stringify(claims));
  const sig = crypto.createHmac('sha256', secret).update(`${head}.${body}`).digest('base64url');
  return `${head}.${body}.${sig}`;
}
export const signJwt = (claims) => signWith(cfg.jwtSecret, claims);

/** Shipped inside every app build (public, like Supabase's anon key). It is signed with the dev secret, so the
 *  gateway swaps it for an anon token signed with this server's private secret before PostgREST sees it. */
const ANON_CLAIMS = { role: 'anon', iss: 'supabase-local', iat: 1764892800, exp: 2080512000 };
export const PUBLIC_ANON_KEY = signWith(DEV_JWT_SECRET, ANON_CLAIMS);
const SERVER_ANON_KEY = signWith(cfg.jwtSecret, ANON_CLAIMS);
function verifyJwt(token) {
  try {
    const [h, b, s] = token.split('.');
    const expect = crypto.createHmac('sha256', cfg.jwtSecret).update(`${h}.${b}`).digest('base64url');
    if (!crypto.timingSafeEqual(Buffer.from(s), Buffer.from(expect))) return null;
    const c = JSON.parse(Buffer.from(b, 'base64url').toString());
    if (c.exp && c.exp < Date.now() / 1000) return null;
    return c;
  } catch { return null; }
}
const bearer = (req) => (req.headers.authorization || '').replace(/^Bearer\s+/i, '') || req.headers.apikey || '';
const userClaims = (req) => { const c = verifyJwt(bearer(req)); return c?.role === 'authenticated' ? c : null; };

// ───────────────────────── helpers ─────────────────────────
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS,HEAD',
  'Access-Control-Allow-Headers':
    'authorization,apikey,content-type,x-client-info,x-upsert,prefer,accept-profile,content-profile,range,cache-control,x-supabase-api-version,accept',
  'Access-Control-Expose-Headers': 'content-range,content-location,x-supabase-api-version',
  'Access-Control-Max-Age': '86400',
};
function send(res, status, body, headers = {}) {
  const isBuf = Buffer.isBuffer(body);
  res.writeHead(status, { ...CORS, ...(isBuf ? {} : { 'Content-Type': 'application/json' }), ...headers });
  res.end(isBuf ? body : body === undefined ? '' : JSON.stringify(body));
}
const authError = (res, status, code, msg) =>
  send(res, status, { code: status, error: code, error_code: code, error_description: msg, msg, message: msg });
const readBody = (req) => new Promise((ok, fail) => {
  const chunks = []; req.on('data', (c) => chunks.push(c)); req.on('end', () => ok(Buffer.concat(chunks))); req.on('error', fail);
});
const readJson = async (req) => { const b = await readBody(req); try { return JSON.parse(b.toString() || '{}'); } catch { return {}; } };
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), ...a);

// ───────────────────────── /auth/v1 ─────────────────────────
const otps = new Map(); // phoneDigits -> {code, exp}

// ── brute-force guard (survives restarts): 5 wrong codes → that number is locked for 6 hours ──
const OTP_MAX_FAILS = 5, OTP_LOCK_MS = 6 * 3600_000;
const clientIp = (req) => String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || req.socket.remoteAddress || '?';
async function ensureGuardTable() {
  await db.query(`create table if not exists auth.login_guard (
    key text primary key, fails int not null default 0, locked_until timestamptz, updated_at timestamptz not null default now())`);
}
/** Minutes left on a lock, or 0. */
async function lockedFor(key) {
  const r = (await db.query('select locked_until from auth.login_guard where key = $1 and locked_until > now()', [key])).rows[0];
  return r ? Math.max(1, Math.ceil((new Date(r.locked_until) - Date.now()) / 60_000)) : 0;
}
async function recordFail(key, max, lockMs) {
  const fails = (await db.query(
    `insert into auth.login_guard (key, fails) values ($1, 1)
     on conflict (key) do update set updated_at = now(),
       fails = case when auth.login_guard.updated_at < now() - interval '24 hours' then 1 else auth.login_guard.fails + 1 end
     returning fails`, [key])).rows[0].fails;
  if (fails >= max) {
    await db.query(`update auth.login_guard set fails = 0, locked_until = now() + $2 * interval '1 millisecond' where key = $1`, [key, lockMs]);
    return { locked: true, left: 0 };
  }
  return { locked: false, left: max - fails };
}
const clearGuard = (key) => db.query('delete from auth.login_guard where key = $1', [key]);
const safeEq = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y); };

// Send limits protect the linked WhatsApp number from being banned: 1 code / 30 s and 5 / hour per phone, 20 / hour per IP.
const sends = new Map();
function throttle(key, minGapMs, maxPerHour) {
  const now = Date.now(), a = (sends.get(key) || []).filter((t) => now - t < 3600_000);
  if (a.length && now - a[a.length - 1] < minGapMs) return Math.ceil((minGapMs - (now - a[a.length - 1])) / 1000);
  if (a.length >= maxPerHour) return Math.ceil((3600_000 - (now - a[0])) / 1000);
  a.push(now); sends.set(key, a); return 0;
}
const OTP_TEXT = (code) =>
  `*ہم-Dard · Hum-Dard*\nآپ کا تصدیقی کوڈ: *${code}*\nYour verification code: *${code}*\n\nیہ 5 منٹ میں ختم ہو جائے گا۔ کسی کو نہ بتائیں۔\nValid for 5 minutes. Never share it with anyone.`;

function userJson(u) {
  const provider = u.phone ? 'phone' : 'email';
  const t = (u.created_at ?? new Date()).toISOString?.() ?? u.created_at;
  return {
    id: u.id, aud: 'authenticated', role: 'authenticated',
    email: u.email ?? '', phone: u.phone ?? '',
    email_confirmed_at: u.email ? t : null, phone_confirmed_at: u.phone ? t : null, confirmed_at: t,
    last_sign_in_at: new Date().toISOString(),
    app_metadata: { provider, providers: [provider] }, user_metadata: u.raw_user_meta_data ?? {},
    identities: [], created_at: t, updated_at: new Date().toISOString(), is_anonymous: false,
  };
}
async function sessionFor(u) {
  const now = Math.floor(Date.now() / 1000), exp = now + 3600;
  const user = userJson(u);
  const access_token = signJwt({
    aud: 'authenticated', iss: `${cfg.publicUrl}/auth/v1`, sub: u.id, iat: now, exp,
    email: user.email, phone: user.phone, role: 'authenticated',
    app_metadata: user.app_metadata, user_metadata: user.user_metadata, session_id: crypto.randomUUID(),
  });
  const refresh_token = crypto.randomBytes(24).toString('base64url');
  await db.query('insert into auth.refresh_tokens (token, user_id) values ($1, $2)', [refresh_token, u.id]);
  return { access_token, token_type: 'bearer', expires_in: 3600, expires_at: exp, refresh_token, user };
}
const digits = (p) => String(p || '').replace(/\D/g, '');

async function handleAuth(req, res, url) {
  const p = url.pathname.replace('/auth/v1', '');
  if (req.method === 'GET' && p === '/settings') {
    return send(res, 200, { external: { phone: true, email: true }, disable_signup: false });
  }
  if (req.method === 'GET' && p === '/health') return send(res, 200, { name: 'GoTrue (local)', version: 'local' });

  if (req.method === 'POST' && p === '/otp') {
    const { phone } = await readJson(req);
    const d = digits(phone);
    if (!/^92\d{10}$/.test(d)) return authError(res, 400, 'validation_failed', 'Invalid phone number');
    const mins = await lockedFor(`otp:${d}`);
    if (mins) return authError(res, 429, 'otp_locked', `OTP_LOCKED:${mins}`);
    if (cfg.otpMode === 'whatsapp') {
      if (!waReady()) return authError(res, 503, 'otp_unavailable', 'OTP_UNAVAILABLE');
      const wait = throttle(`p:${d}`, 30_000, 5) || throttle(`ip:${clientIp(req)}`, 0, 20);
      if (wait) return authError(res, 429, 'over_sms_send_rate_limit', `OTP_WAIT:${wait}`);
      const code = String(crypto.randomInt(100000, 1000000));
      otps.set(d, { code, exp: Date.now() + 5 * 60_000 });
      try { await waSend(d, OTP_TEXT(code)); }
      catch (e) {
        try { await sendOtpFallback(d, code); }
        catch (fallbackError) {
          otps.delete(d);
          log(`📱 OTP delivery failed (${e.message}; fallback ${fallbackError.message})`);
          return e.message === 'NOT_ON_WHATSAPP'
            ? authError(res, 400, 'not_on_whatsapp', 'NOT_ON_WHATSAPP')
            : authError(res, 503, 'otp_unavailable', 'OTP_UNAVAILABLE');
        }
      }
      log(`📱 OTP sent on WhatsApp to +${d}`);
    } else {
      const code = cfg.fixedOtp || String(crypto.randomInt(100000, 1000000));
      otps.set(d, { code, exp: Date.now() + 5 * 60_000 });
      if (!cfg.singlePort) log(`📱 OTP for +${d}: ${code}`);
    }
    return send(res, 200, {});
  }

  if (req.method === 'POST' && p === '/verify') {
    const { phone, token } = await readJson(req);
    const d = digits(phone);
    const key = `otp:${d}`, ipKey = `ipfail:${clientIp(req)}`;
    const mins = (await lockedFor(key)) || (await lockedFor(ipKey));
    if (mins) return authError(res, 429, 'otp_locked', `OTP_LOCKED:${mins}`);
    const o = otps.get(d);
    if (!o || o.exp < Date.now() || !safeEq(o.code, token)) {
      const r = await recordFail(key, OTP_MAX_FAILS, OTP_LOCK_MS);
      await recordFail(ipKey, 30, 3600_000); // one address cannot lock out many numbers
      if (r.locked) { otps.delete(d); log(`🔒 +${d} locked for 6h after ${OTP_MAX_FAILS} wrong codes`); return authError(res, 429, 'otp_locked', 'OTP_LOCKED:360'); }
      return authError(res, 403, 'otp_expired', `OTP_INVALID:${r.left}`);
    }
    otps.delete(d);
    await clearGuard(key);
    const { rows } = await db.query(
      `insert into auth.users (phone, last_sign_in_at) values ($1, now())
       on conflict (phone) do update set last_sign_in_at = now() returning *`, [d]);
    log(`🔓 phone login +${d}`);
    return send(res, 200, await sessionFor(rows[0]));
  }

  if (req.method === 'POST' && p === '/token') {
    const grant = url.searchParams.get('grant_type');
    const body = await readJson(req);
    if (grant === 'password') {
      const pwKey = `pw:${String(body.email ?? '').toLowerCase()}`;
      const lockMin = await lockedFor(pwKey);
      if (lockMin) return authError(res, 429, 'over_request_rate_limit', `LOGIN_LOCKED:${lockMin}`);
      const { rows } = await db.query(
        `update auth.users set last_sign_in_at = now()
          where email = lower($1) and encrypted_password = crypt($2, encrypted_password) returning *`,
        [body.email ?? '', body.password ?? '']);
      if (!rows[0]) {
        const r = await recordFail(pwKey, 8, 15 * 60_000); // staff: 8 wrong passwords → 15 minutes
        if (r.locked) return authError(res, 429, 'over_request_rate_limit', 'LOGIN_LOCKED:15');
        return authError(res, 400, 'invalid_credentials', 'Invalid login credentials');
      }
      await clearGuard(pwKey);
      log(`🔓 staff login ${rows[0].email}`);
      return send(res, 200, await sessionFor(rows[0]));
    }
    if (grant === 'refresh_token') {
      const { rows } = await db.query(
        `update auth.refresh_tokens set revoked = true where token = $1 and not revoked returning user_id`,
        [body.refresh_token ?? '']);
      if (!rows[0]) return authError(res, 400, 'refresh_token_not_found', 'Invalid Refresh Token');
      const u = (await db.query('select * from auth.users where id = $1', [rows[0].user_id])).rows[0];
      return send(res, 200, await sessionFor(u));
    }
    return authError(res, 400, 'unsupported_grant_type', 'Unsupported grant type');
  }

  if (req.method === 'GET' && p === '/user') {
    const c = userClaims(req);
    if (!c) return authError(res, 401, 'bad_jwt', 'Invalid JWT');
    const u = (await db.query('select * from auth.users where id = $1', [c.sub])).rows[0];
    return u ? send(res, 200, userJson(u)) : authError(res, 404, 'user_not_found', 'User not found');
  }

  if (req.method === 'POST' && p === '/logout') {
    const c = userClaims(req);
    if (c) await db.query('update auth.refresh_tokens set revoked = true where user_id = $1', [c.sub]);
    return send(res, 204);
  }
  return authError(res, 404, 'not_found', `Not supported locally: ${req.method} ${p}`);
}

// ───────────────────────── /admin/v1 (ops dashboard: WhatsApp link, backups, locked numbers) ─────────────────────────
async function handleAdminApi(req, res, url) {
  const p = url.pathname.replace('/admin/v1', '');
  // Backup download: opened in a browser tab, so it carries a short-lived signed token instead of a header.
  let m = p.match(/^\/backups\/dl\/([^/]+)$/);
  if (m && req.method === 'GET') {
    const name = decodeURIComponent(m[1]);
    const c = verifyJwt(url.searchParams.get('token') || '');
    const file = backupPath(name);
    if (!c || c.backup !== name || !file || !fs.existsSync(file)) return send(res, 404, { message: 'Not found' });
    markDownloaded(name);
    log(`💾 backup downloaded: ${name}`);
    res.writeHead(200, { 'Content-Type': 'application/gzip', 'Content-Disposition': `attachment; filename="${name}"`,
      'Content-Length': fs.statSync(file).size, 'Cache-Control': 'no-store', ...CORS });
    return fs.createReadStream(file).pipe(res);
  }

  const claims = userClaims(req);
  if (!claims || !(await isAdmin(claims.sub))) return send(res, 403, { message: 'Admins only' });

  if (req.method === 'GET' && p === '/status') {
    const locks = (await db.query(
      `select substr(key, 5) as phone, locked_until from auth.login_guard where key like 'otp:%' and locked_until > now() order by locked_until desc`)).rows;
    const wa = waStatus();
    return send(res, 200, { otp_mode: cfg.otpMode, whatsapp: wa.status === 'qr' ? wa : { ...wa, qr: null }, backups: backupStatus(), locks });
  }
  if (req.method === 'POST' && p === '/whatsapp/connect') {
    await waStart();
    for (let i = 0; i < 16 && ['off', 'connecting'].includes(waStatus().status); i++) await new Promise((r) => setTimeout(r, 500));
    return send(res, 200, waStatus());
  }
  if (req.method === 'POST' && p === '/whatsapp/logout') { await waLogout(); return send(res, 200, waStatus()); }
  if (req.method === 'POST' && p === '/whatsapp/test') {
    const ok = await waNotifySelf('✅ Hum-Dard: WhatsApp is linked. Login codes will be sent from this number.\nواٹس ایپ منسلک ہو گیا — لاگ ان کوڈ اسی نمبر سے جائیں گے۔');
    return send(res, ok ? 200 : 409, { ok });
  }
  if (req.method === 'POST' && p === '/backups') {
    try {
      const name = await createBackup();
      await waNotifySelf(`💾 Hum-Dard: backup ${name} is ready — download it from Admin → Settings.`);
      return send(res, 200, { name, ...backupStatus() });
    } catch (e) { return send(res, e.message === 'BACKUP_RUNNING' ? 409 : 500, { message: e.message }); }
  }
  m = p.match(/^\/backups\/([^/]+)\/link$/);
  if (m && req.method === 'POST') {
    const name = decodeURIComponent(m[1]);
    if (!isBackupName(name) || !fs.existsSync(backupPath(name))) return send(res, 404, { message: 'Not found' });
    const token = signJwt({ backup: name, exp: Math.floor(Date.now() / 1000) + 120 });
    return send(res, 200, { url: `/admin/v1/backups/dl/${encodeURIComponent(name)}?token=${token}` });
  }
  if (req.method === 'POST' && p === '/locks/unlock') {
    const { phone } = await readJson(req);
    await clearGuard(`otp:${digits(phone)}`);
    log(`🔓 admin unlocked +${digits(phone)}`);
    return send(res, 200, { ok: true });
  }
  return send(res, 404, { message: 'Not found' });
}

// ───────────────────────── /rest/v1 → PostgREST ─────────────────────────
function proxyRest(req, res, url) {
  const headers = { ...req.headers };
  delete headers.host;
  if (!headers.authorization && headers.apikey) headers.authorization = `Bearer ${headers.apikey}`;
  if (headers.authorization === `Bearer ${PUBLIC_ANON_KEY}`) headers.authorization = `Bearer ${SERVER_ANON_KEY}`;
  delete headers.apikey;
  const up = http.request({
    host: '127.0.0.1', port: cfg.postgrestPort, method: req.method,
    path: url.pathname.replace('/rest/v1', '') + url.search, headers,
  }, (r) => {
    // PostgREST sends its own CORS headers; a duplicated Allow-Origin makes browsers reject the response.
    const h = Object.fromEntries(Object.entries(r.headers).filter(([k]) => !k.startsWith('access-control-')));
    res.writeHead(r.statusCode, { ...h, ...CORS });
    r.pipe(res);
  });
  up.on('error', (e) => send(res, 502, { message: `PostgREST unavailable: ${e.message}` }));
  req.pipe(up);
}

// ───────────────────────── /storage/v1 ─────────────────────────
const BUCKETS = new Set(['doctor-docs', 'topup-proofs', 'patient-ids']);
const MIME = { pdf: 'application/pdf', png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', webp: 'image/webp' };
const safePath = (bucket, name) => {
  const full = path.resolve(STORAGE_DIR, bucket, name);
  if (!full.startsWith(path.resolve(STORAGE_DIR, bucket) + path.sep)) throw new Error('bad path');
  return full;
};
const isAdmin = async (uid) =>
  (await db.query(`select 1 from public.profiles where id = $1 and role = 'ADMIN' and is_active`, [uid])).rowCount > 0;

function extractUpload(req, body) {
  const ct = req.headers['content-type'] || '';
  const m = ct.match(/boundary=(?:"([^"]+)"|([^;]+))/i);
  if (!ct.startsWith('multipart/') || !m) return { bytes: body, type: ct };
  const boundary = Buffer.from(`--${m[1] || m[2]}`);
  let start = body.indexOf(boundary);
  while (start !== -1) {
    const next = body.indexOf(boundary, start + boundary.length);
    if (next === -1) break;
    const part = body.subarray(start + boundary.length + 2, next - 2); // skip CRLF after boundary, CRLF before next
    const headerEnd = part.indexOf('\r\n\r\n');
    const head = part.subarray(0, headerEnd).toString();
    if (/filename=/i.test(head) || /content-type:/i.test(head)) {
      const type = (head.match(/content-type:\s*([^\r\n]+)/i) || [])[1] || 'application/octet-stream';
      return { bytes: part.subarray(headerEnd + 4), type };
    }
    start = next;
  }
  return { bytes: body, type: ct };
}

async function handleStorage(req, res, url) {
  const p = decodeURIComponent(url.pathname.replace('/storage/v1', ''));

  // Signed download: GET /object/sign/<bucket>/<path>?token=...
  let m = p.match(/^\/object\/sign\/([^/]+)\/(.+)$/);
  if (m && req.method === 'GET') {
    const [, bucket, name] = m;
    const c = verifyJwt(url.searchParams.get('token') || '');
    if (!c || c.url !== `${bucket}/${name}`) return send(res, 400, { message: 'Invalid signature' });
    try {
      const file = safePath(bucket, name);
      const ext = name.split('.').pop().toLowerCase();
      return send(res, 200, fs.readFileSync(file), { 'Content-Type': MIME[ext] || 'application/octet-stream' });
    } catch { return send(res, 404, { message: 'Object not found' }); }
  }

  const claims = userClaims(req);
  if (!claims) return send(res, 401, { statusCode: '401', error: 'Unauthorized', message: 'Invalid JWT' });

  // Create signed URL: POST /object/sign/<bucket>/<path> {expiresIn}
  if (m && req.method === 'POST') {
    const [, bucket, name] = m;
    const { expiresIn = 600 } = await readJson(req);
    if (!BUCKETS.has(bucket)) return send(res, 404, { message: 'Bucket not found' });
    if (name.split('/')[0] !== claims.sub && !(await isAdmin(claims.sub))) {
      return send(res, 403, { statusCode: '403', error: 'Unauthorized', message: 'new row violates row-level security policy' });
    }
    const token = signJwt({ url: `${bucket}/${name}`, exp: Math.floor(Date.now() / 1000) + Number(expiresIn) });
    const enc = name.split('/').map(encodeURIComponent).join('/');
    return send(res, 200, { signedURL: `/object/sign/${bucket}/${enc}?token=${token}` });
  }

  // Upload: POST|PUT /object/<bucket>/<path>   (only into the caller's own "<uid>/" folder)
  m = p.match(/^\/object\/([^/]+)\/(.+)$/);
  if (m && (req.method === 'POST' || req.method === 'PUT')) {
    const [, bucket, name] = m;
    if (!BUCKETS.has(bucket)) return send(res, 404, { message: 'Bucket not found' });
    if (name.split('/')[0] !== claims.sub) {
      return send(res, 403, { statusCode: '403', error: 'Unauthorized', message: 'new row violates row-level security policy' });
    }
    const { bytes } = extractUpload(req, await readBody(req));
    if (bytes.length > 5 * 1024 * 1024) return send(res, 413, { message: 'The object exceeded the maximum allowed size' });
    const file = safePath(bucket, name);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, bytes);
    await db.query('insert into storage.objects (bucket_id, name, owner) values ($1, $2, $3)', [bucket, name, claims.sub]);
    log(`📎 stored ${bucket}/${name} (${bytes.length} bytes)`);
    return send(res, 200, { Key: `${bucket}/${name}`, Id: crypto.randomUUID() });
  }
  return send(res, 404, { message: `Not supported locally: ${req.method} ${p}` });
}

// ───────────────────────── /realtime/v1 (minimal Phoenix protocol) ─────────────────────────
const sockets = new Set();
function startRealtime(server) {
  const wss = new WebSocketServer({ noServer: true });
  server.on('upgrade', (req, sock, head) => {
    if (!req.url.startsWith('/realtime/v1/websocket')) return sock.destroy();
    wss.handleUpgrade(req, sock, head, (ws) => wss.emit('connection', ws, req));
  });
  wss.on('connection', (ws, req) => {
    const url = new URL(req.url, 'http://x');
    const v2 = (url.searchParams.get('vsn') || '1.0.0').startsWith('2');
    const state = { ws, v2, sub: null, topics: new Map() }; // topic -> {joinRef, bindings:[{id,table,col,val}]}
    sockets.add(state);
    const reply = (topic, ref, joinRef, status, response = {}) => out(state, topic, 'phx_reply', { status, response }, ref, joinRef);
    ws.on('message', (raw) => {
      let msg;
      try { msg = JSON.parse(raw.toString()); } catch { return; }
      const [join_ref, ref, topic, event, payload] = Array.isArray(msg)
        ? msg : [msg.join_ref, msg.ref, msg.topic, msg.event, msg.payload];
      if (event === 'heartbeat') return reply(topic, ref, join_ref, 'ok');
      if (event === 'phx_join') {
        const claims = verifyJwt(payload?.access_token || '');
        if (claims?.role === 'authenticated') state.sub = claims.sub;
        const changes = payload?.config?.postgres_changes || [];
        const bindings = changes.map((c, i) => {
          const [col, rest] = String(c.filter || '').split('=');
          return { ...c, id: i + 1, col, val: (rest || '').replace(/^eq\./, '') };
        });
        state.topics.set(topic, { joinRef: join_ref, bindings });
        return reply(topic, ref, join_ref, 'ok', {
          postgres_changes: bindings.map(({ id, event: e, schema, table, filter }) => ({ id, event: e, schema, table, filter })),
        });
      }
      if (event === 'phx_leave') { state.topics.delete(topic); return reply(topic, ref, join_ref, 'ok'); }
      if (event === 'access_token') {
        const claims = verifyJwt(payload?.access_token || '');
        if (claims?.role === 'authenticated') state.sub = claims.sub;
      }
      if (ref) reply(topic, ref, join_ref, 'ok');
    });
    ws.on('close', () => sockets.delete(state));
  });
}
function out(state, topic, event, payload, ref = null, joinRef = null) {
  if (state.ws.readyState !== 1) return;
  state.ws.send(JSON.stringify(state.v2 ? [joinRef, ref, topic, event, payload] : { topic, event, payload, ref, join_ref: joinRef }));
}
function broadcastChange({ table, type, record }) {
  for (const s of sockets) {
    for (const [topic, t] of s.topics) {
      const ids = t.bindings
        .filter((b) => b.table === table && (b.event === '*' || b.event === type))
        // only the row's own participant may receive it (mirrors RLS)
        .filter((b) => b.col && String(record[b.col]) === b.val && b.val === s.sub)
        .map((b) => b.id);
      if (!ids.length) continue;
      out(s, topic, 'postgres_changes', {
        ids,
        // Supabase Realtime wire format: record / old_record (+ columns); the client derives new/old from these.
        data: { schema: 'public', table, commit_timestamp: new Date().toISOString(), type,
                record, old_record: type === 'INSERT' ? undefined : { id: record.id }, columns: [], errors: null },
      }, null, t.joinRef);
    }
  }
}
async function listenChanges() {
  const c = new pg.Client({ connectionString: cfg.dbUrl });
  await c.connect();
  c.on('notification', (n) => { try { broadcastChange(JSON.parse(n.payload)); } catch {} });
  await c.query('listen humdard_changes');
}

// ───────────────────────── scheduler (pg_cron equivalent) ─────────────────────────
async function runJobs() {
  try {
    const r = (await db.query('select internal.run_scheduled_jobs() r')).rows[0].r;
    const did = Object.entries(r).filter(([, v]) => v > 0);
    if (did.length) log('⏰ jobs:', JSON.stringify(Object.fromEntries(did)));
  } catch (e) { log('⏰ job error', e.message); }
}

// ───────────────────────── servers ─────────────────────────
const WEB_MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json',
  '.wasm': 'application/wasm', '.png': 'image/png', '.ico': 'image/x-icon', '.css': 'text/css', '.otf': 'font/otf',
  '.ttf': 'font/ttf', '.svg': 'image/svg+xml', '.webmanifest': 'application/manifest+json', '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg', '.webp': 'image/webp', '.woff2': 'font/woff2', '.txt': 'text/plain; charset=utf-8',
  '.xml': 'application/xml' };
function serveWeb(req, res) {
  const webRoot = path.resolve(cfg.webRoot);
  let u;
  try { u = decodeURIComponent(new URL(req.url, 'http://x').pathname); } catch { u = '/'; }
  // The app lives under /app/ (its <base href>), so /app needs the trailing slash.
  if (u === '/app') { res.writeHead(301, { Location: '/app/' }); return res.end(); }
  const isFile = (f) => f.startsWith(webRoot) && fs.existsSync(f) && fs.statSync(f).isFile();
  let file = path.join(webRoot, u);
  if (!isFile(file) && isFile(path.join(file, 'index.html'))) file = path.join(file, 'index.html');
  // Unknown paths: the app's shell under /app/, the website's home page elsewhere.
  if (!isFile(file)) file = path.join(webRoot, u.startsWith('/app/') ? 'app' : '', 'index.html');
  if (!fs.existsSync(file)) { res.writeHead(404); return res.end('Web build missing — run: npm run build-web'); }
  res.writeHead(200, { 'Content-Type': WEB_MIME[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(file).pipe(res);
}

export async function startGateway() {
  const api = http.createServer(async (req, res) => {
    if (req.method === 'OPTIONS') {
      // Echo requested headers: supabase clients send several x-* headers that vary by version.
      const asked = req.headers['access-control-request-headers'];
      return send(res, 204, undefined, asked ? { 'Access-Control-Allow-Headers': asked } : {});
    }
    const url = new URL(req.url, cfg.publicUrl);
    try {
      if (url.pathname.startsWith('/auth/v1')) return await handleAuth(req, res, url);
      if (url.pathname.startsWith('/rest/v1')) return proxyRest(req, res, url);
      if (url.pathname.startsWith('/storage/v1')) return await handleStorage(req, res, url);
      if (url.pathname.startsWith('/admin/v1')) return await handleAdminApi(req, res, url);
      if (url.pathname === '/healthz') return send(res, 200, { ok: true });
      if (url.pathname.startsWith('/download/')) return serveDownload(req, res, url);
      if (cfg.singlePort && (req.method === 'GET' || req.method === 'HEAD')) return serveWeb(req, res);
      if (url.pathname === '/') return send(res, 200, { name: 'Hum-Dard backend', ok: true });
      send(res, 404, { message: 'Not found' });
    } catch (e) {
      log('💥', req.method, url.pathname, e.message);
      if (!res.headersSent) send(res, 500, { message: e.message });
    }
  });
  startRealtime(api);
  await listenChanges();
  await new Promise((ok) => api.listen(cfg.gatewayPort, '0.0.0.0', ok));

  // Flutter web build (SPA): own port locally, same port as the API in production.
  if (!cfg.singlePort) {
    const web = http.createServer((req, res) => (req.url.startsWith('/download/')
      ? serveDownload(req, res, new URL(req.url, 'http://x')) : serveWeb(req, res)));
    await new Promise((ok) => web.listen(cfg.webPort, '0.0.0.0', ok));
  }

  await ensureGuardTable();
  log(`🔑 OTP mode: ${cfg.otpMode}`);
  waResume().catch(() => {}); // re-open the linked WhatsApp session (if the admin linked one)
  if (cfg.autoBackup) {
    const tick = () => backupTick(waNotifySelf).catch(() => {});
    setTimeout(tick, 60_000);
    setInterval(tick, 30 * 60_000);
  }

  await runJobs();
  setInterval(runJobs, cfg.jobIntervalMs);
}

/** /download/<file> → files in deploy/download (the Android APK), sent as a download. */
function serveDownload(req, res, url) {
  const name = path.basename(decodeURIComponent(url.pathname));
  const file = path.join(path.resolve(cfg.downloadDir), name);
  if (!fs.existsSync(file) || !fs.statSync(file).isFile()) return send(res, 404, { message: 'Not found' });
  res.writeHead(200, {
    'Content-Type': name.endsWith('.apk') ? 'application/vnd.android.package-archive' : 'application/octet-stream',
    'Content-Disposition': `attachment; filename="${name}"`,
    'Content-Length': fs.statSync(file).size,
    'Cache-Control': 'no-cache',
  });
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(file).pipe(res);
}
