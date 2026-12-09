// Tiny helpers to drive the Flutter web app through its accessibility tree (open with ?a11y=1).
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import puppeteer from 'puppeteer-core';

export const APP = process.env.APP_URL || 'http://localhost:3000/app'; // the website is at "/", the app at "/app/"
export const SHOTS = path.resolve('shots');
fs.mkdirSync(SHOTS, { recursive: true });
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let shotNo = 0;
export async function launch() {
  return puppeteer.launch({
    executablePath: process.env.CHROME || 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    headless: true,
    args: ['--no-first-run', '--disable-features=Translate'],
  });
}

/** One user = one isolated browser context (own localStorage/session). */
export async function openAs(browser, who) {
  const ctx = await browser.createBrowserContext();
  const page = await ctx.newPage();
  await page.setViewport({ width: 412, height: 915, deviceScaleFactor: 1 });
  page.on('console', (m) => { if (m.text().includes('[HumDard]')) console.log(`   ⚠ [${who}] ${m.text().split('\n')[0]}`); });
  page.on('pageerror', (e) => {
    const lines = String(e.stack || e.message).split(String.fromCharCode(10)).slice(0, 14);
    console.log(`   ⚠ [${who}] pageerror ${lines.join(' | ')}`);
  });
  await page.goto(`${APP}/?a11y=1#/`, { waitUntil: 'networkidle0' });
  await sleep(1500);
  return new Driver(page, who);
}

export class Driver {
  constructor(page, who) { this.page = page; this.who = who; }

  async shot(name) {
    await sleep(400);
    const file = path.join(SHOTS, `${String(++shotNo).padStart(2, '0')}-${this.who}-${name}.png`);
    await this.page.screenshot({ path: file });
    console.log(`   📸 ${path.basename(file)}`);
  }

  /** Centre of the smallest visible node whose text/label contains `text` (index picks among matches). */
  async find(text, { index = 0, role = null, timeout = 10000, top = false, exact = false } = {}) {
    const t0 = Date.now();
    while (Date.now() - t0 < timeout) {
      const hit = await this.page.evaluate((text, index, role, top, exact) => {
        const nodes = [...document.querySelectorAll('flt-semantics, input, textarea, [role]')];
        const matches = nodes.filter((e) => {
          const s = `${e.getAttribute('aria-label') || ''} ${e.textContent || ''} ${e.getAttribute('placeholder') || ''} ${e.value ?? ''}`;
          if (exact ? ![e.getAttribute('aria-label'), e.textContent, e.value].some((v) => (v || '').trim() === text) : !s.includes(text)) return false;
          if (role && e.getAttribute('role') !== role) return false;
          return true;
        });
        // innermost matches only (a big container also "contains" the text), then on-screen ones
        const inner = matches
          .filter((e) => !matches.some((o) => o !== e && e.contains(o)))
          .filter((e) => {
            const r = e.getBoundingClientRect();
            return r.width > 0 && r.height > 0 && r.bottom > 0 && r.top < innerHeight;
          });
        const el = inner[index];
        if (!el) return null;
        const r = el.getBoundingClientRect();
        return { x: r.left + r.width / 2, y: top ? r.top + 24 : r.top + r.height / 2 };
      }, text, index, role, top, exact);
      if (hit) return hit;
      await sleep(250);
    }
    throw new Error(`[${this.who}] not found: "${text}"`);
  }

  async has(text, timeout = 3000) {
    try { await this.find(text, { timeout }); return true; } catch { return false; }
  }

  async tap(text, opts = {}) {
    let p = await this.find(text, opts);
    const vh = this.page.viewport().height;
    for (let i = 0; i < 4 && (p.y > vh - 50 || p.y < 70); i++) {
      // bring the target comfortably on screen before clicking
      await this.page.mouse.move(206, vh / 2);
      await this.page.mouse.wheel({ deltaY: p.y - vh / 2 });
      await sleep(400);
      p = await this.find(text, opts);
    }
    const vw = this.page.viewport().width;
    for (let i = 0; i < 4 && (p.x > vw - 10 || p.x < 10); i++) {
      // horizontally scrollable strips (tab bars, chip rows)
      await this.page.mouse.move(vw / 2, p.y);
      await this.page.mouse.wheel({ deltaX: p.x - vw / 2 });
      await sleep(400);
      p = await this.find(text, opts);
    }
    await this.page.mouse.click(p.x, p.y);
    await sleep(opts.wait ?? 700);
  }

  /** Scroll the Flutter scroll view until `text` is on screen. */
  async scrollTo(text, { max = 15 } = {}) {
    for (let i = 0; i < max; i++) {
      if (await this.has(text, 400)) return;
      await this.page.mouse.move(206, 500);
      await this.page.mouse.wheel({ deltaY: 350 });
      await sleep(350);
    }
    throw new Error(`[${this.who}] could not scroll to "${text}"`);
  }

  /** Searchable city/area pickers: open it, type the query, tap the matching result row. */
  async pick(opener, query, result = query, { openerOpts = {}, resultOpts = {} } = {}) {
    await this.tap(opener, { wait: 1200, ...openerOpts });
    await this.type(query);
    await sleep(600);
    await this.tap(result, { wait: 1500, ...resultOpts });
  }

  async type(text) { await this.page.keyboard.type(text, { delay: 15 }); await sleep(300); }

  /** Tap a field (by its label/hint/nearby text) then type. */
  async fill(text, value, opts = {}) {
    await this.tap(text, { ...opts, wait: 400 });
    await this.type(value);
  }

  async upload(tileText, file) {
    const [chooser] = await Promise.all([this.page.waitForFileChooser({ timeout: 10000 }), this.tap(tileText, { wait: 100 })]);
    await chooser.accept([file]);
    await sleep(900);
  }

  async waitFor(text, timeout = 15000) { await this.find(text, { timeout }); }

  /** Tap a field showing `current`, delete its contents, type a new value. */
  async replace(current, value, { at = current, exact = false, chars = current.length + 2 } = {}) {
    await this.tap(at, { wait: 300, exact });
    await this.page.keyboard.press('End');
    for (let i = 0; i < chars; i++) await this.page.keyboard.press('Backspace');
    await this.type(value);
  }

  async reload() {
    await this.page.reload({ waitUntil: 'networkidle0' });
    await sleep(2000);
  }
}

/** Write a small solid-colour PNG (valid file) for document uploads. */
export function makePng(file, [r, g, b] = [14, 124, 123], w = 120, h = 80) {
  const crc = (buf) => { let c, n = -1; for (const x of buf) { c = (n ^ x) & 0xff; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; n = (n >>> 8) ^ c; } return (n ^ -1) >>> 0; };
  const chunk = (type, data) => { const len = Buffer.alloc(4); len.writeUInt32BE(data.length); const td = Buffer.concat([Buffer.from(type), data]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([len, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  const row = Buffer.concat([Buffer.from([0]), Buffer.alloc(w * 3).map((_, i) => [r, g, b][i % 3])]);
  const raw = Buffer.concat(Array(h).fill(row));
  fs.writeFileSync(file, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]));
  return file;
}
