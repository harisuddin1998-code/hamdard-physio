import assert from 'node:assert/strict';
import fs from 'node:fs';
import { launch, sleep, Driver } from './lib.mjs';

const browser = await launch();
const errors = [];
fs.mkdirSync('shots/ui-review', { recursive: true });
try {
  const page = await browser.newPage();
  page.on('pageerror', e => errors.push(e.message));
  for (const width of [360, 768, 1440]) {
    await page.setViewport({ width, height: 900, deviceScaleFactor: 1 });
    await page.goto('http://localhost:3000', { waitUntil: 'networkidle2' });
    for (const lang of ['en', 'ur']) {
      await page.click(`[data-lang="${lang}"]`);
      await sleep(600);
      assert.equal(await page.evaluate(() => document.documentElement.dir), lang === 'ur' ? 'rtl' : 'ltr');
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), `Site overflow ${width} ${lang}`);
      if (width < 980) {
        assert(await page.$eval('#nav', n => n.inert));
        await page.click('#burger');
        assert.equal(await page.$eval('#burger', n => n.getAttribute('aria-expanded')), 'true');
        await page.keyboard.press('Escape');
        assert(await page.$eval('#nav', n => n.inert));
      }
      await page.screenshot({ path: `shots/ui-review/site-${width}-${lang}.png` });
    }
  }
  for (const width of [360, 1440]) {
    await page.setViewport({ width, height: 900, deviceScaleFactor: 1 });
    for (const lang of ['en', 'ur']) {
      await page.evaluate(l => localStorage.setItem('flutter.lang', JSON.stringify(l)), lang);
      await page.goto('http://localhost:3000/app/?a11y=1#/', { waitUntil: 'networkidle2' });
      await page.reload({ waitUntil: 'networkidle2' });
      await sleep(1800);
      const d = new Driver(page, `landing-${width}-${lang}`);
      await d.waitFor('Hum-Dard');
      if (lang === 'ur') await d.waitFor('ماہر کی دیکھ بھال');
      await page.screenshot({ path: `shots/ui-review/app-${width}-${lang}.png` });
      if (lang === 'en') {
        await d.scrollTo('I need a physiotherapist');
        await d.tap('I need a physiotherapist');
        await d.waitFor('Send code');
      }
    }
  }
  assert.deepEqual(errors, [], 'Browser runtime errors');
  console.log('PASS: website 360/768/1440 English + Urdu, menu accessibility, app 360/1440 English + Urdu, patient login navigation.');
} finally {
  await browser.close();
}
