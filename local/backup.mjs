// Backups: one .tar.gz = full database dump (pg_dump) + every uploaded file (CNIC photos, doctor documents).
// Kept in <data>/backups (last 7). A backup on the same disk does not protect against losing the server, so the
// admin dashboard (and WhatsApp) nags until the newest backup has been downloaded to another machine.
import { spawn } from 'node:child_process';
import { createCipheriv, randomBytes } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { cfg } from './config.mjs';

const DIR = path.join(cfg.dataPath, 'backups');
const STATE = path.join(DIR, 'state.json');
const KEEP = 7;
const NAME = /^humdard-\d{8}-\d{6}\.tar\.gz(?:\.enc)?$/;
const log = (...a) => console.log(new Date().toISOString().slice(11, 19), '💾', ...a);
fs.mkdirSync(DIR, { recursive: true });

const loadState = () => { try { return JSON.parse(fs.readFileSync(STATE, 'utf8')); } catch { return { downloaded: {}, remindedAt: null }; } };
const saveState = (s) => fs.writeFileSync(STATE, JSON.stringify(s));
const exe = (n) => path.join(cfg.pgBin, process.platform === 'win32' ? `${n}.exe` : n);

function run(cmd, args, opts = {}) {
  return new Promise((ok, no) => {
    const p = spawn(cmd, args, { ...opts, stdio: ['ignore', 'ignore', 'pipe'] });
    let err = ''; p.stderr.on('data', (d) => (err += d));
    p.on('error', no);
    p.on('close', (c) => (c === 0 ? ok() : no(new Error(`${path.basename(cmd)} exited ${c}: ${err.slice(-300)}`))));
  });
}

export const isBackupName = (n) => NAME.test(n || '');

export function listBackups() {
  const downloaded = loadState().downloaded;
  return fs.readdirSync(DIR).filter(isBackupName).sort().reverse().map((name) => {
    const s = fs.statSync(path.join(DIR, name));
    return { name, size: s.size, created: s.mtime.toISOString(), downloaded_at: downloaded[name] ?? null };
  });
}

/** What the dashboard banner needs: is the newest backup still waiting to be downloaded? */
export function backupStatus() {
  const list = listBackups();
  const latest = list[0] ?? null;
  return { backups: list, latest, needs_download: !!latest && !latest.downloaded_at, running: busy };
}

export function markDownloaded(name) {
  const s = loadState(); s.downloaded[name] = new Date().toISOString(); saveState(s);
}
export function backupPath(name) { return isBackupName(name) ? path.join(DIR, name) : null; }

let busy = false;
export async function createBackup() {
  if (busy) throw new Error('BACKUP_RUNNING');
  busy = true;
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  const encrypted = !!cfg.backupKey;
  if (cfg.singlePort && !encrypted) throw new Error('BACKUP_ENCRYPTION_KEY_REQUIRED');
  const name = `humdard-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}.tar.gz${encrypted ? '.enc' : ''}`;
  const dump = path.join(cfg.dataPath, 'db-dump.sql');
  const archiveName = name.replace(/\.enc$/, '');
  const archiveTmp = path.join(DIR, `${archiveName}.part`);
  const tmp = path.join(DIR, `${name}.part`);
  try {
    log('creating', name);
    await run(exe('pg_dump'), ['-h', '127.0.0.1', '-p', String(cfg.pgPort), '-U', 'postgres', '--no-owner', '--clean', '--if-exists', '-f', dump, 'postgres']);
    // Paths are relative to the data dir: GNU tar on Windows would read "C:\" as a remote host.
    const files = ['db-dump.sql', ...(fs.existsSync(cfg.storageDir) ? [path.relative(cfg.dataPath, cfg.storageDir)] : [])];
    const fwd = (f) => f.split(path.sep).join('/');
    await run('tar', ['-czf', fwd(path.relative(cfg.dataPath, archiveTmp)), ...files.map(fwd)], { cwd: cfg.dataPath });
    if (encrypted) {
      const key = Buffer.from(cfg.backupKey, 'base64');
      if (key.length !== 32) throw new Error('BACKUP_ENCRYPTION_KEY_INVALID');
      const iv = randomBytes(12);
      const cipher = createCipheriv('aes-256-gcm', key, iv);
      const input = fs.createReadStream(archiveTmp);
      const output = fs.createWriteStream(tmp);
      await new Promise((resolve, reject) => {
        output.on('finish', resolve); output.on('error', reject); input.on('error', reject);
        output.write(Buffer.concat([Buffer.from('HDBK1'), iv]));
        input.pipe(cipher).pipe(output, { end: false });
        cipher.on('end', () => { output.write(cipher.getAuthTag()); output.end(); });
      });
      fs.unlinkSync(archiveTmp);
    } else fs.renameSync(archiveTmp, tmp);
    fs.renameSync(tmp, path.join(DIR, name));
    for (const old of listBackups().slice(KEEP)) { try { fs.unlinkSync(path.join(DIR, old.name)); } catch {} }
    log('done', name, `${(fs.statSync(path.join(DIR, name)).size / 1e6).toFixed(1)} MB`);
    return name;
  } finally {
    busy = false;
    try { fs.unlinkSync(dump); } catch {}
    try { fs.unlinkSync(tmp); } catch {}
  }
}

/** Daily: make a backup if none in the last 24h, and remind (once a day) while the newest one is not downloaded. */
export async function backupTick(notify) {
  const { latest, needs_download } = backupStatus();
  const age = latest ? Date.now() - new Date(latest.created).getTime() : Infinity;
  if (age > 24 * 3600_000) {
    try {
      const name = await createBackup();
      await notify?.(`💾 Hum-Dard: new backup ready (${name}). Open Admin → Settings and download it to your own computer.\nنیا بیک اپ تیار ہے — ایڈمن ← سیٹنگز سے اپنے کمپیوٹر میں ڈاؤنلوڈ کریں۔`);
      const s = loadState(); s.remindedAt = Date.now(); saveState(s);
    } catch (e) { log('auto backup failed', e.message); }
    return;
  }
  if (needs_download) {
    const s = loadState();
    if (!s.remindedAt || Date.now() - s.remindedAt > 24 * 3600_000) {
      await notify?.('⏰ Hum-Dard: the latest backup has NOT been downloaded yet. Admin → Settings → Download.\nبیک اپ ابھی ڈاؤنلوڈ نہیں ہوا۔');
      s.remindedAt = Date.now(); saveState(s);
    }
  }
}
