import assert from 'node:assert/strict';
import { createHash, createPrivateKey, createPublicKey } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { inflateSync } from 'node:zlib';
import test from 'node:test';
import '../forms.js';
import {
  computeClientFingerprint,
  inspectWebCaptureForm,
  inspectWebForms,
  isNonSubmitAction,
  pickHiddenCaptureUsername,
  probeTotpQr,
  registrableDomain,
  registrableDomainSync,
} from '../crypto/noise.mjs';
import * as protocol from '../protocol.mjs';
import { initTestProtocol, installWasmFetch } from './helpers/wasm.mjs';

const { extractFieldInput, materializeForm } = globalThis.KeevaForms;
const wasmUrl = new URL('../crypto/noise.wasm', import.meta.url);
const utf8 = new TextEncoder();
const decodeUtf8 = new TextDecoder('utf-8', { fatal: true });

async function instantiateWasm() {
  const wasmBytes = await readFile(wasmUrl);
  let api;
  const { instance } = await WebAssembly.instantiate(wasmBytes, {
    webcrypto: {
      fill_random(address, length) {
        try {
          crypto.getRandomValues(new Uint8Array(api.memory.buffer, address, length));
          return 0;
        } catch {
          return -1;
        }
      },
    },
  });
  api = instance.exports;
  return api;
}

test('real WASM protocol_config loads frozen constants, 20 WEB_TOTP_ERRORS metadata entries, and PASSKEY_POLICY into protocol.mjs', async () => {
  const api = await instantiateWasm();
  const len = api.protocol_config();
  assert.ok(len > 0 && len <= 65535);
  const raw = JSON.parse(decodeUtf8.decode(new Uint8Array(api.memory.buffer, api.noise_output(), len)));
  const loaded = await initTestProtocol();
  assert.deepEqual(loaded, raw);
  assert.equal(Object.isFrozen(loaded), true);
  assert.equal(Object.isFrozen(loaded.APPEARANCE_SETTINGS), true);
  assert.equal(Object.isFrozen(loaded.FIELDS_BY_SET), true);
  assert.equal(Object.isFrozen(loaded.WEB_TOTP_ERRORS), true);
  assert.equal(Object.keys(loaded.WEB_TOTP_ERRORS).length, 20);
  for (const [code, meta] of Object.entries(loaded.WEB_TOTP_ERRORS)) {
    assert.deepEqual(Object.keys(meta).sort(), ['retry', 'tone'], `${code} must carry metadata only`);
    assert.equal(typeof meta.retry, 'boolean');
    assert.ok(['error', 'info'].includes(meta.tone));
  }
  assert.equal(Object.isFrozen(loaded.PASSKEY_POLICY), true);
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('excludedCredential'), {
    disposition: 'reject',
    exception: 'InvalidStateError',
  });
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('invalidOrigin'), {
    disposition: 'reject',
    exception: 'SecurityError',
  });
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('rpIdMismatch'), {
    disposition: 'reject',
    exception: 'SecurityError',
  });
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('saveFailed'), {
    disposition: 'reject',
    exception: 'NotAllowedError',
  });
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('readOnly'), {
    disposition: 'reject',
    exception: 'NotAllowedError',
  });
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('cancelled'), {
    disposition: 'reject',
    exception: 'NotAllowedError',
  });
  assert.deepEqual(protocol.resolvePasskeyErrorDisposition('unavailable'), {
    disposition: 'fallback',
  });
  assert.equal(protocol.resolveWebTotpError('readbackUncertain').retry, false);
  assert.equal(protocol.resolveWebTotpError('cancelled').tone, 'info');
  assert.deepEqual(protocol.resolveWebTotpError('futureUnknownCode'), { retry: false, tone: 'error' });
  assert.equal(Object.isFrozen(loaded.WEB_CREDENTIAL_ERRORS), true);
  assert.equal(Object.keys(loaded.WEB_CREDENTIAL_ERRORS).length, 12);
  assert.equal(protocol.resolveWebCredentialError('readbackUncertain').retry, false);
  assert.equal(protocol.resolveWebCredentialError('cancelled').tone, 'info');
  assert.equal(protocol.resolveWebCredentialError('saveFailed').retry, true);
  assert.deepEqual(protocol.resolveWebCredentialError('futureUnknownCode'), { retry: false, tone: 'error' });
});

test('protocol.mjs validators enforce shared TOTP digit and page URL rules from WASM config', async () => {
  const config = await initTestProtocol();
  for (const valid of ['000000', '123456', '1234567', '94287082']) {
    assert.equal(protocol.isValidTotpCode(valid), true);
  }
  for (const invalid of ['', '12345', '123456789', '12345a', ' 123456', 123456, null]) {
    assert.equal(protocol.isValidTotpCode(invalid), false);
  }

  for (const valid of [
    'http://localhost:8080/login',
    'https://example.test/auth?next=1',
    'https://[::1]:443/path',
  ]) {
    assert.equal(protocol.isValidPageUrl(valid), true);
  }
  for (const invalid of [
    '',
    null,
    'file:///synthetic.png',
    'ftp://example.test/',
    'https://user@example.test/',
    'https://example.test/\nlogin',
    'https://example.test/\u0085login',
    'https://example.test:0/',
    `https://example.test/${'a'.repeat(config.MAX_URL_BYTES)}`,
    `https://example.test/${'é'.repeat(1024)}`,
  ]) {
    assert.equal(protocol.isValidPageUrl(invalid), false);
  }
});

test('real WASM inspect_web_forms classifies fields and rejects malformed framing while dead classify_field_role export is removed', async (t) => {
  const restore = installWasmFetch();
  t.after(restore);
  const api = await instantiateWasm();
  assert.equal(api.classify_field_role, undefined, 'dead classify_field_role WASM export must be removed');
  const descriptions = [
    '',
    'Sign in',
    'SIGN-IN',
    'log_in',
    '/login',
    '账号登录',
    '立即登入',
    'Sign up',
    'Create an account',
    'Change password',
    'Subscribe',
    '/login Subscribe to updates',
    'Register',
    'Checkout',
    '忘记密码',
    'Confirm access Verify',
    '/sessions/sudo',
    '安全验证',
    '/settings/profile Save',
  ];
  const fields = [
    { type: 'text', autocomplete: 'username', name: '', id: '' },
    { type: 'text', autocomplete: 'section-a webauthn username', name: '', id: '' },
    { type: 'password', autocomplete: 'current-password', name: '', id: '' },
    { type: 'text', autocomplete: 'one-time-code', name: '', id: '' },
    { type: 'number', autocomplete: 'one-time-code', name: '', id: '' },
    { type: 'password', autocomplete: 'one-time-code', name: '', id: '' },
    { type: 'email', autocomplete: '', name: '', id: '' },
    { type: 'email', autocomplete: 'email', name: '', id: '' },
    { type: 'tel', autocomplete: 'username', name: '', id: '' },
    { type: 'text', autocomplete: '', name: 'user_name', id: '' },
    { type: 'password', autocomplete: 'new-password', name: '', id: '' },
    { type: 'text', autocomplete: 'cc-number', name: 'login', id: '' },
    { type: 'text', autocomplete: 'off', name: 'app_otp', id: 'app_totp', placeholder: 'XXXXXX' },
    { type: 'text', autocomplete: 'off', name: '', id: '', placeholder: 'XXXXXX' },
    { type: 'text', autocomplete: '', name: 'two_factor_code', id: '' },
    { type: 'text', autocomplete: '', name: 'code', id: '' },
    { type: 'text', autocomplete: '', name: 'user_code', id: '' },
    { type: 'text', autocomplete: '', name: 'postal_code', id: '', placeholder: '000000' },
    { type: 'text', autocomplete: '', name: 'captcha_code', id: '', placeholder: '图形验证码' },
    { type: 'text', autocomplete: '', name: '', id: '', placeholder: '一次性密码' },
  ];

  const validRoles = new Set([null, 'username', 'password', 'totp']);
  for (const description of descriptions) {
    const groups = fields.map((spec) => ({
      context: { path: description, controlLabels: [], ownerMeta: [] },
      fields: [extractFieldInput(spec)],
    }));
    const reply = await inspectWebForms({ groups, fallbackField: null });
    assert.equal(reply.groups.length, fields.length);
    for (let i = 0; i < fields.length; i++) {
      const spec = fields[i];
      const form = materializeForm([spec], reply.groups[i]);
      const formRole =
        form.username === spec
          ? 'username'
          : form.password === spec
            ? 'password'
            : form.totp === spec
              ? 'totp'
              : null;
      assert.ok(validRoles.has(formRole), `unexpected role ${formRole}`);
    }
  }

  const loginCheck = await inspectWebForms({
    groups: [
      {
        context: { path: '/login', controlLabels: ['Sign in'], ownerMeta: [] },
        fields: [
          extractFieldInput({ type: 'text', autocomplete: 'username', name: 'user', id: '' }),
          extractFieldInput({ type: 'password', autocomplete: 'current-password', name: 'pw', id: '' }),
          extractFieldInput({ type: 'text', autocomplete: 'one-time-code', name: 'otp', id: '' }),
        ],
      },
      {
        context: { path: '/checkout', controlLabels: ['Pay'], ownerMeta: [] },
        fields: [
          extractFieldInput({ type: 'text', autocomplete: 'one-time-code', name: 'code', id: '' }),
          extractFieldInput({ type: 'text', autocomplete: '', name: 'postal_code', id: '', placeholder: '000000' }),
        ],
      },
    ],
    fallbackField: extractFieldInput({ type: 'text', autocomplete: 'off', name: 'app_otp', id: 'app_totp', placeholder: 'XXXXXX' }),
  });
  assert.deepEqual(loginCheck, {
    groups: [
      { username: 0, password: 1, totp: 2, totpCells: null, explicitTotp: [2] },
      { username: null, password: null, totp: null, totpCells: null, explicitTotp: [] },
    ],
    fallback: 'totp',
  });

  // Framing validation errors return -1 cleanly.
  const inputPtr = api.noise_input();
  new Uint8Array(api.memory.buffer, inputPtr, 4).set([10, 0, 0x41, 0x42]);
  assert.equal(api.inspect_web_forms(1), -1);
  new Uint8Array(api.memory.buffer, inputPtr, 3).set([65, 0, 0]);
  assert.equal(api.inspect_web_forms(3), -1);
});

test('real WASM inspect_web_capture_form classifies change-password, signup, login, and non-password forms', async (t) => {
  const restore = installWasmFetch();
  t.after(restore);
  const api = await instantiateWasm();

  const change3 = await inspectWebCaptureForm({
    context: { path: '/settings/password', controlLabels: ['Update password'], ownerMeta: [] },
    fields: [
      extractFieldInput({ type: 'text', autocomplete: 'username', name: 'user', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'current-password', name: 'old_pw', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'new_pw', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'confirm_pw', id: '' }),
    ],
  });
  assert.deepEqual(change3, {
    kind: 'changePassword',
    username: 0,
    currentPassword: 1,
    newPassword: 2,
    confirmPassword: 3,
  });

  const change2CurrentNew = await inspectWebCaptureForm({
    context: { path: '/account/security', controlLabels: ['Save'], ownerMeta: [] },
    fields: [
      extractFieldInput({ type: 'password', autocomplete: 'current-password', name: 'current', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'next', id: '' }),
    ],
  });
  assert.deepEqual(change2CurrentNew, {
    kind: 'changePassword',
    username: null,
    currentPassword: 0,
    newPassword: 1,
    confirmPassword: null,
  });

  const change2Confirm = await inspectWebCaptureForm({
    context: { path: '/reset-password', controlLabels: ['Reset password'], ownerMeta: [] },
    fields: [
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'new_password', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'confirm_password', id: '' }),
    ],
  });
  assert.deepEqual(change2Confirm, {
    kind: 'changePassword',
    username: null,
    currentPassword: null,
    newPassword: 0,
    confirmPassword: 1,
  });

  const signup = await inspectWebCaptureForm({
    context: { path: '/signup', controlLabels: ['Create account'], ownerMeta: [] },
    fields: [
      extractFieldInput({ type: 'email', autocomplete: 'email', name: 'email', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'password', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'new-password', name: 'confirm', id: '' }),
    ],
  });
  assert.deepEqual(signup, {
    kind: 'signup',
    username: 0,
    currentPassword: null,
    newPassword: 1,
    confirmPassword: 2,
  });

  const login = await inspectWebCaptureForm({
    context: { path: '/login', controlLabels: ['Sign in'], ownerMeta: [] },
    fields: [
      extractFieldInput({ type: 'text', autocomplete: 'username', name: 'user', id: '' }),
      extractFieldInput({ type: 'password', autocomplete: 'current-password', name: 'pw', id: '' }),
    ],
  });
  assert.deepEqual(login, {
    kind: 'login',
    username: 0,
    currentPassword: null,
    newPassword: 1,
    confirmPassword: null,
  });

  const nonPassword = await inspectWebCaptureForm({
    context: { path: '/search', controlLabels: ['Search'], ownerMeta: [] },
    fields: [
      extractFieldInput({ type: 'text', autocomplete: 'off', name: 'q', id: '' }),
    ],
  });
  assert.deepEqual(nonPassword, {
    kind: 'none',
    username: null,
    currentPassword: null,
    newPassword: null,
    confirmPassword: null,
  });

  // Malformed framing returns -1 cleanly.
  const inputPtr = api.noise_input();
  new Uint8Array(api.memory.buffer, inputPtr, 2).set([50, 0]);
  assert.equal(api.inspect_web_capture_form(2), -1);
});

test('real WASM isNonSubmitAction, pickHiddenCaptureUsername, and registrableDomain exports', async (t) => {
  const restore = installWasmFetch();
  t.after(restore);

  assert.equal(await isNonSubmitAction('Show password'), true);
  assert.equal(await isNonSubmitAction('忘记密码'), true);
  assert.equal(await isNonSubmitAction('Cancel'), true);
  assert.equal(await isNonSubmitAction('Next / 下一步'), false);
  assert.equal(await isNonSubmitAction('Sign in'), false);

  const hiddenIdx = await pickHiddenCaptureUsername([
    extractFieldInput({ type: 'hidden', autocomplete: '', name: 'csrf_token', id: '' }),
    extractFieldInput({ type: 'email', autocomplete: 'username', name: 'Username', id: 'hidden-user' }),
  ]);
  assert.equal(hiddenIdx, 1);

  assert.equal(
    await pickHiddenCaptureUsername([
      extractFieldInput({ type: 'password', autocomplete: 'username', name: 'fake', id: '' }),
      extractFieldInput({ type: 'hidden', autocomplete: '', name: 'state', id: '' }),
    ]),
    null,
  );

  assert.equal(await registrableDomain('accounts.google.com'), 'google.com');
  assert.equal(registrableDomainSync('myaccount.google.com'), 'google.com');
  assert.equal(await registrableDomain('a.github.io'), 'a.github.io');
  assert.equal(await registrableDomain('b.github.io'), 'b.github.io');
  assert.equal(await registrableDomain('auth.example.co.uk'), 'example.co.uk');
  assert.equal(await registrableDomain('localhost'), null);
  assert.equal(await registrableDomain('127.0.0.1'), null);
  assert.equal(await registrableDomain('::1'), null);
});

function decodeSubFilteredGrayPng(pngBytes) {
  let pos = 8;
  let width = 0;
  let height = 0;
  const idats = [];
  while (pos < pngBytes.length) {
    const len = pngBytes.readUInt32BE(pos);
    const type = pngBytes.subarray(pos + 4, pos + 8).toString('ascii');
    const data = pngBytes.subarray(pos + 8, pos + 8 + len);
    if (type === 'IHDR') {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
    } else if (type === 'IDAT') {
      idats.push(data);
    }
    pos += 12 + len;
  }
  const raw = inflateSync(Buffer.concat(idats));
  const luma = new Uint8Array(width * height);
  for (let y = 0; y < height; y++) {
    const row = y * (width + 1);
    assert.equal(raw[row], 1);
    let prev = 0;
    for (let x = 0; x < width; x++) {
      prev = (raw[row + 1 + x] + prev) & 0xff;
      luma[y * width + x] = prev;
    }
  }
  return { luma, width, height };
}

function renderPackedQr(size, hex, scale = 4, quiet = 4) {
  const bytes = Buffer.from(hex, 'hex');
  const edge = (size + quiet * 2) * scale;
  const luma = new Uint8Array(edge * edge).fill(255);
  for (let my = 0; my < size; my++) {
    for (let mx = 0; mx < size; mx++) {
      const bitIndex = my * size + mx;
      const dark = (bytes[bitIndex >> 3] & (1 << (bitIndex & 7))) !== 0;
      if (!dark) continue;
      for (let dy = 0; dy < scale; dy++) {
        const py = (my + quiet) * scale + dy;
        for (let dx = 0; dx < scale; dx++) {
          const px = (mx + quiet) * scale + dx;
          luma[py * edge + px] = 0;
        }
      }
    }
  }
  return { luma, width: edge, height: edge };
}

test('real WASM probe_totp_qr and probeTotpQr accept TOTP QR, reject URL/HOTP/blank/invalid and zero memory', async (t) => {
  const webTotpSrc = await readFile(
    new URL('../../../crates/keeva_core/tests/chrome/web_totp_extension.mjs', import.meta.url),
    'utf8',
  );
  const b64 = webTotpSrc.match(/const QR_PNG = '([^']+)';/)[1];
  const totp = decodeSubFilteredGrayPng(Buffer.from(b64, 'base64'));
  const plainUrl = renderPackedQr(
    25,
    '7f1bfd831a0876d9d1edeaafdb45593748a3e05f557f80c300edd8a5378f14915d7c58c101a35c68ddb2fda3f555b446da8fe488ff016aa2fe65540f9a8cd4c5f3ababde7e578fb520402b7f51fe01',
  );
  const hotp = renderPackedQr(
    29,
    '7f69c23fa8c60976bd13dd2e14a9db55f1748340a6e05f55f507a04f00f90f2bfd9017b50c5b0e18472027190dcd8c537ac73b55295ec4e944b2c34eaa6230d461ad457ad8cb63787eaf9f7f00a229c2dfb65709aad6885de5fba92b92457659f3fd20b864fab7290100',
  );
  const blank = { luma: new Uint8Array(64 * 64).fill(255), width: 64, height: 64 };

  const api = await instantiateWasm();
  const ptr = api.qr_input();
  new Uint8Array(api.memory.buffer, ptr, totp.luma.length).set(totp.luma);
  assert.equal(api.probe_totp_qr(totp.width, totp.height), 1);
  assert.equal(
    new Uint8Array(api.memory.buffer, ptr, totp.luma.length).every((b) => b === 0),
    true,
  );

  for (const negative of [plainUrl, hotp, blank]) {
    new Uint8Array(api.memory.buffer, ptr, negative.luma.length).set(negative.luma);
    assert.equal(api.probe_totp_qr(negative.width, negative.height), 0);
    assert.equal(
      new Uint8Array(api.memory.buffer, ptr, negative.luma.length).every((b) => b === 0),
      true,
    );
  }
  assert.equal(api.probe_totp_qr(15, 15), -1);
  assert.equal(api.probe_totp_qr(321, 64), -1);
  assert.equal(api.probe_totp_qr(64, 321), -1);

  const restore = installWasmFetch();
  t.after(restore);

  assert.equal(await probeTotpQr(totp.luma, totp.width, totp.height), true);
  assert.equal(await probeTotpQr(plainUrl.luma, plainUrl.width, plainUrl.height), false);
  assert.equal(await probeTotpQr(hotp.luma, hotp.width, hotp.height), false);
  assert.equal(await probeTotpQr(blank.luma, blank.width, blank.height), false);
  assert.equal(await probeTotpQr(totp.luma, 15, 15), false);
  assert.equal(await probeTotpQr(totp.luma, 321, 64), false);
  assert.equal(await probeTotpQr(totp.luma.subarray(0, 10), totp.width, totp.height), false);
  assert.equal(await probeTotpQr(Array.from(blank.luma), 64, 64), false);
});

test('real WASM client_fingerprint matches SHA-256(domain || X25519 pubkey) and zeroes input buffer', async (t) => {
  const restore = installWasmFetch();
  t.after(restore);

  const privateKey = new Uint8Array(32).fill(11);
  const pkcs8Header = Buffer.from('302e020100300506032b656e04220420', 'hex');
  const privKeyObj = createPrivateKey({
    key: Buffer.concat([pkcs8Header, Buffer.from(privateKey)]),
    format: 'der',
    type: 'pkcs8',
  });
  const spki = createPublicKey(privKeyObj).export({ format: 'der', type: 'spki' });
  const rawPub = spki.subarray(spki.length - 32);
  const digest = createHash('sha256')
    .update(Buffer.from('Keeva/ClientFingerprint/v1\n', 'utf8'))
    .update(rawPub)
    .digest();
  const expected = `${digest.subarray(0, 2).toString('hex').toUpperCase()}-${digest.subarray(2, 4).toString('hex').toUpperCase()}`;

  const api = await instantiateWasm();
  const inPtr = api.noise_input();
  new Uint8Array(api.memory.buffer, inPtr, 32).set(privateKey);
  assert.equal(api.client_fingerprint(32), 9);
  assert.equal(
    new Uint8Array(api.memory.buffer, inPtr, 32).every((b) => b === 0),
    true,
  );
  assert.equal(api.client_fingerprint(31), -1);

  const fp = await computeClientFingerprint(privateKey);
  assert.equal(fp, expected);
  assert.match(fp, /^[0-9A-F]{4}-[0-9A-F]{4}$/);
  await assert.rejects(() => computeClientFingerprint(new Uint8Array(16)), TypeError);
});
