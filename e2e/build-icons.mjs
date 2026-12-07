// Rasterize the existing brand SVG; no generated/redrawn artwork.
// Run from e2e/: node build-icons.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { launch } from './lib.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const logo = fs.readFileSync(path.join(root, 'site/assets/logo.svg'), 'utf8');
const browser = await launch();
try {
  const page = await browser.newPage();
  async function render(relative, size, maskable = false) {
    await page.setViewport({ width: size, height: size, deviceScaleFactor: 1 });
    const svg = maskable
      ? logo.replace('rx="18"', 'rx="0"').replace('<path d="M32', '<g transform="translate(8 8) scale(.75)"><path d="M32').replace('</svg>', '</g></svg>')
      : logo;
    await page.setContent(`<style>html,body{margin:0;width:100%;height:100%;overflow:hidden}svg{display:block;width:100%;height:100%}</style>${svg}`);
    const target = path.join(root, relative);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    await page.screenshot({ path: target, omitBackground: !maskable });
    console.log(`${relative}: ${size}x${size}`);
  }
  for (const [density, size] of Object.entries({ mdpi: 48, hdpi: 72, xhdpi: 96, xxhdpi: 144, xxxhdpi: 192 })) {
    await render(`app/android/app/src/main/res/mipmap-${density}/ic_launcher.png`, size);
  }
  await render('app/web/favicon.png', 32);
  for (const size of [192, 512]) {
    await render(`app/web/icons/Icon-${size}.png`, size);
    await render(`app/web/icons/Icon-maskable-${size}.png`, size, true);
  }
} finally {
  await browser.close();
}
