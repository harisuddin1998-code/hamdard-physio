import { cfg } from './config.mjs';

/**
 * Provider-neutral OTP fallback interface.
 * The endpoint must be an operator-owned HTTPS service that accepts JSON
 * { phone, code, ttl_seconds } and returns 2xx only after accepting delivery.
 * No success is simulated when the endpoint is absent or unavailable.
 */
export async function sendOtpFallback(phone, code) {
  if (!cfg.otpFallbackUrl) throw new Error('OTP_UNAVAILABLE');
  if (!/^https:\/\//i.test(cfg.otpFallbackUrl) || !cfg.otpFallbackSecret) throw new Error('OTP_FALLBACK_MISCONFIGURED');
  const r = await fetch(cfg.otpFallbackUrl, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${cfg.otpFallbackSecret}` },
    body: JSON.stringify({ phone: `+${phone}`, code, ttl_seconds: 300 }),
    signal: AbortSignal.timeout(8000),
  });
  if (!r.ok) throw new Error(`OTP_FALLBACK_HTTP_${r.status}`);
}
