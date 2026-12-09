// WhatsApp link for OTP delivery. The admin scans a QR once (Settings tab) and the server then sends
// every login code from that WhatsApp number. The session is kept in <data>/whatsapp-auth until the admin unlinks.
// Uses the unofficial WhatsApp Web protocol (Baileys): WhatsApp can ban a number that sends spam, so the
// gateway throttles sends and only ever messages people who just asked for a code.
import fs from 'node:fs';
import path from 'node:path';
import pino from 'pino';
import QRCode from 'qrcode';
import { cfg } from './config.mjs';

const AUTH_DIR = path.join(cfg.dataPath, 'whatsapp-auth');
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), '💬', ...a);

let B = null;            // baileys module (lazy: only loaded when WhatsApp is used)
let sock = null;
let starting = false;
let wanted = false;      // false after the admin unlinks, so we do not reconnect
let retry = 0;
const st = { status: 'off', qr: null, number: null, since: null, error: null };

export const waStatus = () => ({ status: st.status, qr: st.qr, number: st.number, since: st.since, error: st.error });
export const waReady = () => st.status === 'open' && !!sock;
const set = (patch) => Object.assign(st, patch, patch.status ? { since: new Date().toISOString() } : {});

function wipeAuth() { try { fs.rmSync(AUTH_DIR, { recursive: true, force: true }); } catch {} }

/** Start (or resume) the WhatsApp connection. Safe to call repeatedly. */
export async function waStart() {
  wanted = true;
  if (sock || starting) return;
  starting = true;
  try {
    B ??= await import('@whiskeysockets/baileys');
    const { state, saveCreds } = await B.useMultiFileAuthState(AUTH_DIR);
    let version;
    try { version = (await B.fetchLatestBaileysVersion()).version; } catch {}
    const s = B.makeWASocket({
      auth: state, ...(version ? { version } : {}),
      logger: pino({ level: 'silent' }),
      browser: ['Hum-Dard', 'Chrome', '1.0'],
      markOnlineOnConnect: false, syncFullHistory: false, generateHighQualityLinkPreview: false,
    });
    sock = s;
    set({ status: 'connecting', error: null });
    s.ev.on('creds.update', saveCreds);
    s.ev.on('connection.update', async (u) => {
      if (s !== sock) return;
      if (u.qr) {
        try { set({ status: 'qr', qr: await QRCode.toDataURL(u.qr, { width: 360, margin: 2 }) }); } catch {}
      }
      if (u.connection === 'open') {
        retry = 0;
        set({ status: 'open', qr: null, error: null, number: String(s.user?.id || '').split(/[:@]/)[0] });
        log(`linked as +${st.number}`);
      }
      if (u.connection === 'close') {
        const code = u.lastDisconnect?.error?.output?.statusCode;
        sock = null;
        try { s.end?.(undefined); } catch {}
        if (code === B.DisconnectReason.loggedOut) {
          // Unlinked from the phone (WhatsApp → Linked devices → log out): forget everything.
          wipeAuth(); wanted = false;
          set({ status: 'off', qr: null, number: null, error: 'Unlinked from the phone' });
          log('logged out from the phone');
        } else if (wanted) {
          set({ status: 'connecting', qr: code === B.DisconnectReason.restartRequired ? st.qr : null });
          const wait = Math.min(30_000, 1500 * ++retry);
          log(`connection closed (${code}); reconnecting in ${Math.round(wait / 1000)}s`);
          setTimeout(() => { if (wanted) waStart().catch(() => {}); }, wait);
        }
      }
    });
  } catch (e) {
    sock = null;
    set({ status: 'off', error: e.message });
    log('start failed', e.message);
  } finally { starting = false; }
}

/** Resume a previously linked session on boot. */
export async function waResume() {
  if (fs.existsSync(path.join(AUTH_DIR, 'creds.json'))) await waStart();
}

/** Admin pressed "Unlink": log the device out of WhatsApp and forget the session. */
export async function waLogout() {
  wanted = false;
  const s = sock; sock = null;
  try { await s?.logout?.(); } catch {}
  try { s?.end?.(undefined); } catch {}
  wipeAuth();
  set({ status: 'off', qr: null, number: null, error: null });
  log('unlinked by admin');
}

const withTimeout = (p, ms) => Promise.race([p, new Promise((_, no) => setTimeout(() => no(new Error('WA_TIMEOUT')), ms))]);

/** Send a text to a Pakistani number given as digits (923001234567). Throws WA_OFFLINE / NOT_ON_WHATSAPP / WA_TIMEOUT. */
export async function waSend(digits, text) {
  if (!waReady()) throw new Error('WA_OFFLINE');
  const [r] = (await withTimeout(sock.onWhatsApp(`${digits}@s.whatsapp.net`), 15_000)) || [];
  if (!r?.exists) throw new Error('NOT_ON_WHATSAPP');
  await withTimeout(sock.sendMessage(r.jid, { text }), 20_000);
}

/** Message the linked number itself (backup reminders etc.). Never throws. */
export async function waNotifySelf(text) {
  try { if (waReady() && st.number) await withTimeout(sock.sendMessage(`${st.number}@s.whatsapp.net`, { text }), 20_000); return true; }
  catch (e) { log('self-notify failed', e.message); return false; }
}
