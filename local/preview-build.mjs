import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { cfg, ROOT } from './config.mjs';
import { PUBLIC_ANON_KEY } from './gateway.mjs';

// Rebuild the local preview without resetting its database or deleting output folders.
const out = path.join(ROOT, 'local', '.web');
const result = spawnSync(cfg.flutter, ['build', 'web', '--release', '--base-href', '/app/',
  '--output', path.join(out, 'app'),
  `--dart-define=SUPABASE_URL=${cfg.publicUrl}`,
  `--dart-define=SUPABASE_ANON_KEY=${PUBLIC_ANON_KEY}`],
  { cwd: path.join(ROOT, 'app'), shell: process.platform === 'win32', stdio: 'inherit' });
if (result.status !== 0) process.exit(result.status || 1);
fs.cpSync(path.join(ROOT, 'site'), out, { recursive: true });
