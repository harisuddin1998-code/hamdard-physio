import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const TOOLS = process.env.HUMDARD_TOOLS || path.resolve(ROOT, '..', 'tools');

export const cfg = {
  tools: TOOLS,
  pgBin: path.join(TOOLS, 'pg17', 'pgsql', 'bin'),
  postgrestExe: path.join(TOOLS, 'postgrest', 'postgrest.exe'),
  flutter: path.join(TOOLS, 'flutter', 'bin', process.platform === 'win32' ? 'flutter.bat' : 'flutter'),
  dataDir: path.join(ROOT, 'local', '.data', 'pg'),
  pgPort: 54322,
  postgrestPort: 54330,
  gatewayPort: 54321,
  webPort: 3000,
  dbUrl: 'postgres://postgres@127.0.0.1:54322/postgres',
  publicUrl: 'http://localhost:54321',
  jwtSecret: process.env.HUMDARD_JWT_SECRET || 'humdard-local-dev-jwt-secret-not-for-production-0001',
  // Local dev: every phone gets this OTP (also printed in the console). Set HUMDARD_RANDOM_OTP=1 for random codes.
  fixedOtp: process.env.HUMDARD_RANDOM_OTP ? null : '123456',
  jobIntervalMs: 60_000,
};
