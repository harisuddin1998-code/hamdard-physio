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
    const code = cfg.fixedOtp || String(crypto.randomInt(100000, 999999));
    otps.set(d, { code, exp: Date.now() + 5 * 60_000, tries: 0 });
    log(`📱 OTP for +${d}: ${code}`);
    return send(res, 200, {});
  }

  if (req.method === 'POST' && p === '/verify') {
    const { phone, token } = await readJson(req);
    const d = digits(phone);
    const o = otps.get(d);
    if (!o || o.exp < Date.now() || ++o.tries > 5 || o.code !== String(token)) {
      return authError(res, 403, 'otp_expired', 'Token has expired or is invalid');
    }
    otps.delete(d);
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
      const { rows } = await db.query(
        `update auth.users set last_sign_in_at = now()
          where email = lower($1) and encrypted_password = crypt($2, encrypted_password) returning *`,
        [body.email ?? '', body.password ?? '']);
      if (!rows[0]) return authError(res, 400, 'invalid_credentials', 'Invalid login credentials');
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
