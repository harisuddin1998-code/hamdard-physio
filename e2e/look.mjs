// Quick visual tour for design review: landing → login → patient home → new request form.
import { launch, openAs, sleep } from './lib.mjs';
const b = await launch();
const p = await openAs(b, 'look');
await sleep(2500);
await p.shot('landing');
await p.tap('I need a physiotherapist', { wait: 1500 });
await p.shot('phone');
await p.fill('0300 1234567', process.env.PHONE || '03001111111');
await p.tap('Send code', { wait: 1500 });
await p.shot('otp');
await p.type('123456');
await sleep(4000);
await p.shot('home');
await p.page.mouse.wheel({ deltaY: 700 }); await sleep(800);
await p.shot('home-scrolled');
await p.tap('Back / neck pain', { wait: 2000 });
await p.shot('new-post');
await b.close();
