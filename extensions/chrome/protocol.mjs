import { getLoadedProtocolConfig, loadProtocolConfig } from './crypto/noise.mjs';

const utf8 = new TextEncoder();
const FALLBACK_WEB_TOTP_ERROR = Object.freeze({
  title: '无法绑定验证码',
  text: '请在 Keeva 中检查本次请求',
  retry: false,
  tone: 'error',
});

export function ensureProtocolConfig() {
  return loadProtocolConfig();
}

export function protocolConfig() {
  return getLoadedProtocolConfig();
}

export function resolveWebTotpError(code) {
  const errors = protocolConfig().WEB_TOTP_ERRORS;
  return (code && Object.hasOwn(errors, code)) ? errors[code] : FALLBACK_WEB_TOTP_ERROR;
}

export function resolvePasskeyErrorDisposition(code) {
  const policy = protocolConfig().PASSKEY_POLICY;
  if (code && Object.hasOwn(policy.exceptionByError, code)) {
    return { disposition: 'reject', exception: policy.exceptionByError[code] };
  }
  if (!code || policy.fallbackEligibleErrors.includes(code)) {
    return { disposition: 'fallback' };
  }
  return { disposition: 'reject', exception: 'NotAllowedError' };
}

export function isValidTotpCode(code) {
  if (typeof code !== 'string') return false;
  const { TOTP_MIN_DIGITS, TOTP_MAX_DIGITS } = protocolConfig();
  if (code.length < TOTP_MIN_DIGITS || code.length > TOTP_MAX_DIGITS) return false;
  for (let i = 0; i < code.length; i++) {
    const ch = code.charCodeAt(i);
    if (ch < 48 || ch > 57) return false;
  }
  return true;
}

export function isValidPageUrl(pageUrl) {
  if (typeof pageUrl !== 'string' || pageUrl.length === 0) return false;
  const { MAX_URL_BYTES } = protocolConfig();
  if (utf8.encode(pageUrl).length > MAX_URL_BYTES) return false;
  for (let i = 0; i < pageUrl.length; i++) {
    const ch = pageUrl.charCodeAt(i);
    if (ch <= 0x1f || (ch >= 0x7f && ch <= 0x9f)) return false;
  }
  let parsed;
  try {
    parsed = new URL(pageUrl);
  } catch {
    return false;
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return false;
  if (parsed.username || parsed.password || parsed.port === '0') return false;
  return true;
}
