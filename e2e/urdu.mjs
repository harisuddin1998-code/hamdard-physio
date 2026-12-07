// Urdu screenshot tour (run after flow.mjs, which leaves a patient, an approved doctor and appointments behind).
import { launch, openAs, sleep } from './lib.mjs';
const b = await launch();

const p = await openAs(b, 'ur-patient');
await p.tap('اردو', { exact: true, wait: 1500 });
await p.shot('landing');
await p.page.mouse.wheel({ deltaY: 600 }); await sleep(800);
await p.shot('landing-how');
await p.tap('مجھے فزیوتھراپسٹ چاہیے', { wait: 1500 });
await p.fill('0300 1234567', '03001111111');
await p.shot('phone');
await p.tap('کوڈ بھیجیں', { exact: true, wait: 1500 });
await p.type('123456');
await sleep(4000);
await p.shot('home');
await p.page.mouse.wheel({ deltaY: 600 }); await sleep(800);
await p.shot('home-scrolled');
await p.tap('اپنی ضرورت بتائیں', { exact: true, wait: 2000 });
await p.shot('new-post');

const d = await openAs(b, 'ur-doctor');
await d.tap('اردو', { exact: true, wait: 1500 });
await d.tap('میں فزیوتھراپسٹ ہوں', { wait: 1500 });
await d.fill('0300 1234567', '03101111111');
await d.tap('کوڈ بھیجیں', { exact: true, wait: 1500 });
await d.type('123456');
await sleep(4500);
await d.shot('leads');
await d.tap('اپائنٹمنٹس', { exact: true, wait: 2000 });
await d.shot('appointments');
await d.tap('والٹ', { exact: true, wait: 2000 });
await d.shot('wallet');
await b.close();
