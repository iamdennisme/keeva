import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFile } from 'node:fs/promises';
import { webcrypto } from 'node:crypto';
const source = await readFile(new URL('../passkey_page.js', import.meta.url), 'utf8');
const tick = () => new Promise(resolve => setImmediate(resolve));
function fixture(readyFirst = false) {
  const document = new EventTarget(), window = new EventTarget(), requests = [], native = [];
  const channel = Buffer.from(webcrypto.getRandomValues(new Uint8Array(16))).toString('hex');
  const requestEvent = `keeva-passkey-request:${channel}`;
  const responseEvent = `keeva-passkey-response:${channel}`;
  document.addEventListener(requestEvent, event => requests.push(event.detail));
  if (readyFirst) {
    document.addEventListener('keeva-passkey-ping', () =>
      document.dispatchEvent(new CustomEvent('keeva-passkey-ready', { detail: { channel } })));
  }
  class PublicKeyCredential {}
  class AuthenticatorAttestationResponse {}
  class AuthenticatorAssertionResponse {}
  const credentials = {
    create: options => { native.push(['create', options]); return Promise.resolve('native-create'); },
    get: options => { native.push(['get', options]); return Promise.resolve('native-get'); },
  };
  const ctx = vm.createContext({ document, window, navigator: { credentials }, location: { hostname: 'example.com' },
    PublicKeyCredential, AuthenticatorAttestationResponse, AuthenticatorAssertionResponse,
    Event, EventTarget, CustomEvent, ArrayBuffer, Uint8Array, DOMException, atob, btoa, setTimeout, clearTimeout,
    crypto: webcrypto });
  vm.runInContext(source, ctx);
  if (!readyFirst) document.dispatchEvent(new CustomEvent('keeva-passkey-ready', { detail: { channel } }));
  return { ctx, channel, credentials, document, window, requests, native, PublicKeyCredential,
    AuthenticatorAttestationResponse, AuthenticatorAssertionResponse,
    reply(detail) {
      document.dispatchEvent(new CustomEvent(responseEvent, {
        detail: { channel, id: requests.findLast(x => x.action === 'begin').id, ...detail },
      }));
    } };
}
const options = () => ({ publicKey: { challenge: Uint8Array.of(1, 2, 3), rpId: 'example.com' } });
const b64 = bytes => Buffer.from(bytes).toString('base64url');
const assertion = () => ({ id: b64([1]), rawId: b64([1]), type: 'public-key', authenticatorAttachment: 'platform',
  response: { clientDataJSON: b64([2]), authenticatorData: b64([3]), signature: b64([4]), userHandle: b64([5]) },
  clientExtensionResults: {} });

test('non-public-key and conditional create pass the exact options to native', async () => {
  const f = fixture(), plain = { password: true }, conditionalCreate = { ...options(), mediation: 'conditional' };
  assert.equal(await f.credentials.get(plain), 'native-get');
  assert.equal(await f.credentials.create(conditionalCreate), 'native-create');
  assert.equal(f.native[0][1], plain); assert.equal(f.native[1][1], conditionalCreate); assert.equal(f.requests.length, 0);
});

test('conditional get intercepts via conditionalBegin, falls back cleanly, and aborts via conditionalCancel', async () => {
  const f = fixture(), conditional = { ...options(), mediation: 'conditional' };
  const pending = f.credentials.get(conditional);
  assert.equal(f.requests[0].action, 'conditionalBegin');
  assert.equal(f.requests[0].kind, 'assert');
  const reqId = f.requests[0].id;
  f.document.dispatchEvent(new CustomEvent(`keeva-passkey-response:${f.channel}`, {
    detail: { channel: f.channel, id: reqId, action: 'fallback', code: 'locked' },
  }));
  assert.equal(await pending, 'native-get');
  assert.equal(f.native[0][1], conditional);

  const ac = new AbortController();
  const second = f.credentials.get({ ...conditional, signal: ac.signal });
  const secondId = f.requests.findLast(x => x.action === 'conditionalBegin').id;
  ac.abort();
  await assert.rejects(second, { name: 'AbortError' });
  assert.equal(f.requests.at(-1).action, 'conditionalCancel');
  assert.equal(f.requests.at(-1).id, secondId);
});

test('conditional get coexists with modal requests and resolves independently', async () => {
  const f = fixture();
  const condPending = f.credentials.get({ ...options(), mediation: 'conditional' });
  const modalPending = f.credentials.get(options());
  const condId = f.requests.find(x => x.action === 'conditionalBegin').id;
  const modalId = f.requests.find(x => x.action === 'begin').id;
  assert.notEqual(condId, modalId);
  f.reply({ action: 'fallback', code: 'cancelled' });
  assert.equal(await modalPending, 'native-get');
  const data = assertion();
  f.document.dispatchEvent(new CustomEvent(`keeva-passkey-response:${f.channel}`, {
    detail: { channel: f.channel, id: condId, action: 'result', responseJson: JSON.stringify(data) },
  }));
  const result = await condPending;
  assert.ok(result instanceof f.PublicKeyCredential);
  assert.deepEqual(Buffer.from(result.response.signature), Buffer.from([4]));
});

test('readiness handshake works for either injection order and binary descriptors serialize', async () => {
  for (const first of [false, true]) {
    const f = fixture(first), value = options();
    value.publicKey.allowCredentials = [{ type: 'public-key', id: Uint8Array.of(7, 8) }];
    const pending = f.credentials.get(value);
    const parsed = JSON.parse(f.requests[0].requestJson);
    assert.equal(parsed.challenge, 'AQID'); assert.equal(parsed.allowCredentials[0].id, 'Bwg');
    f.reply({ action: 'fallback', code: 'cancelled' });
    assert.equal(await pending, 'native-get');
  }
});

test('pre-abort and mid-flight abort never fall back to native', async () => {
  const f = fixture(), early = new AbortController(); early.abort();
  await assert.rejects(f.credentials.get({ ...options(), signal: early.signal }), { name: 'AbortError' });
  const mid = new AbortController(), pending = f.credentials.get({ ...options(), signal: mid.signal });
  mid.abort(); await assert.rejects(pending, { name: 'AbortError' });
  assert.equal(f.native.length, 0); assert.equal(f.requests.at(-1).action, 'cancel');
  f.reply({ action: 'result', responseJson: JSON.stringify(assertion()) }); await tick();
  assert.equal(f.native.length, 0);
});

test('assertion facade has observable WebAuthn prototypes, bytes and JSON', async () => {
  const f = fixture(), data = assertion(), pending = f.credentials.get(options());
  f.reply({ action: 'result', responseJson: JSON.stringify(data) }); const result = await pending;
  assert.ok(result instanceof f.PublicKeyCredential);
  assert.ok(result.response instanceof f.AuthenticatorAssertionResponse);
  assert.deepEqual(Buffer.from(result.rawId), Buffer.from([1]));
  assert.deepEqual(Buffer.from(result.response.signature), Buffer.from([4]));
  assert.deepEqual(JSON.parse(JSON.stringify(result.toJSON())), data);
  assert.deepEqual(JSON.parse(JSON.stringify(result.getClientExtensionResults())), {});
  assert.throws(() => { result.id = 'changed'; }, TypeError);
});

test('registration facade supports ES256 public key accessors and credProps', async () => {
  const f = fixture(), value = options();
  delete value.publicKey.rpId;
  Object.assign(value.publicKey, { rp: { name: 'Synthetic' }, user: { id: Uint8Array.of(8), name: 'user' },
    pubKeyCredParams: [{ type: 'public-key', alg: -7 }], extensions: { credProps: true } });
  const pending = f.credentials.create(value), parsed = JSON.parse(f.requests[0].requestJson);
  assert.equal(parsed.rp.id, 'example.com'); assert.equal(parsed.user.id, 'CA');
  const data = { ...assertion(), response: { clientDataJSON: b64([2]), attestationObject: b64([3]),
    authenticatorData: b64([4]), publicKey: b64([5]), publicKeyAlgorithm: -7, transports: ['internal'] },
    clientExtensionResults: { credProps: { rk: true } } };
  f.reply({ action: 'result', responseJson: JSON.stringify(data) }); const result = await pending;
  assert.ok(result.response instanceof f.AuthenticatorAttestationResponse);
  assert.deepEqual(Buffer.from(result.response.getAuthenticatorData()), Buffer.from([4]));
  assert.deepEqual(Buffer.from(result.response.getPublicKey()), Buffer.from([5]));
  assert.equal(result.response.getPublicKeyAlgorithm(), -7);
  assert.deepEqual([...result.response.getTransports()], ['internal']);
  assert.equal(result.getClientExtensionResults().credProps.rk, true);
});

test('optional extensions are intercepted and sanitized while mandatory unsupported extensions or cross-platform fall back', async () => {
  const f = fixture();
  const createValue = (extensions, authenticatorAttachment) => {
    const value = options();
    delete value.publicKey.rpId;
    Object.assign(value.publicKey, {
      rp: { name: 'Synthetic' },
      user: { id: Uint8Array.of(8), name: 'user' },
      pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
      ...(extensions ? { extensions } : {}),
      ...(authenticatorAttachment ? { authenticatorSelection: { authenticatorAttachment } } : {}),
    });
    return value;
  };

  // Optional create extensions are intercepted and stripped of raw binary payloads.
  const optCreate = createValue({
    credProps: true,
    largeBlob: { support: 'preferred' },
    prf: { eval: { first: Uint8Array.of(1, 2, 3, 4) } },
    googleLegacyAppidSupport: true,
    credentialProtectionPolicy: 'userVerificationOptional',
    enforceCredentialProtectionPolicy: false,
    minPinLength: true,
    hmacCreateSecret: true,
    uvm: true,
  });
  const pendingCreate = f.credentials.create(optCreate);
  assert.equal(f.requests.at(-1).action, 'begin');
  const parsedCreate = JSON.parse(f.requests.at(-1).requestJson);
  assert.deepEqual(parsedCreate.extensions, { credProps: true, largeBlob: { support: 'preferred' } });
  assert.equal('prf' in parsedCreate.extensions, false);
  f.reply({ action: 'fallback', code: 'unavailable' });
  assert.equal(await pendingCreate, 'native-create');

  // Optional get extensions are intercepted; raw binary fields are omitted.
  const optGet = options();
  optGet.publicKey.extensions = {
    appid: 'https://www.gstatic.com/securitykey/origins.json',
    googleLegacyAppidSupport: true,
    uvm: true,
    prf: {},
  };
  const pendingGet = f.credentials.get(optGet);
  assert.equal(f.requests.at(-1).action, 'begin');
  const parsedGet = JSON.parse(f.requests.at(-1).requestJson);
  assert.equal(parsedGet.extensions, undefined);
  f.reply({ action: 'fallback', code: 'unavailable' });
  assert.equal(await pendingGet, 'native-get');

  const beforeFallbackCount = f.requests.length;
  // Mandatory unsupported extensions on create fall back directly without emitting begin.
  for (const ext of [
    { largeBlob: { support: 'required' } },
    { enforceCredentialProtectionPolicy: true },
    { payment: { isPayment: true } },
  ]) {
    assert.equal(await f.credentials.create(createValue(ext)), 'native-create');
  }
  assert.equal(await f.credentials.create(createValue({}, 'cross-platform')), 'native-create');

  // Mandatory unsupported extensions on get fall back directly without emitting begin.
  for (const ext of [
    { largeBlob: { read: true } },
    { largeBlob: { write: Uint8Array.of(9) } },
    { prf: { eval: { first: Uint8Array.of(9) } } },
    { prf: { evalByCredential: { abc: { first: Uint8Array.of(9) } } } },
    { payment: { isPayment: true } },
  ]) {
    const value = options();
    value.publicKey.extensions = ext;
    assert.equal(await f.credentials.get(value), 'native-get');
  }
  assert.equal(f.requests.length, beforeFallbackCount);
});

test('failed or uncertain persistence never starts another native registration', async () => {
  for (const code of ['saveFailed', 'readbackUncertain', 'saveBlocked']) {
    const f = fixture(), value = options();
    Object.assign(value.publicKey, { rp: { name: 'Synthetic' }, user: { id: Uint8Array.of(8), name: 'user' },
      pubKeyCredParams: [{ type: 'public-key', alg: -7 }] });
    const pending = f.credentials.create(value);
    f.reply({ action: 'reject', code, exception: 'NotAllowedError' });
    await assert.rejects(pending, { name: 'NotAllowedError' });
    assert.equal(f.native.length, 0);
  }
});

test('malformed authenticated registration rejects without a second native registration', async () => {
  const f = fixture(), value = options();
  Object.assign(value.publicKey, { rp: { name: 'Synthetic' }, user: { id: Uint8Array.of(8), name: 'user' },
    pubKeyCredParams: [{ type: 'public-key', alg: -7 }] });
  const pending = f.credentials.create(value);
  f.reply({ action: 'result', responseJson: '{invalid-json' });
  await assert.rejects(pending, { name: 'UnknownError' });
  assert.equal(f.native.length, 0);
});

test('pageshow restores interception after pagehide without retaining the old request', async () => {
  const f = fixture(true), first = f.credentials.get(options());
  f.window.dispatchEvent(new Event('pagehide'));
  await assert.rejects(first, { name: 'AbortError' });
  f.window.dispatchEvent(new Event('pageshow'));
  const next = f.credentials.get(options());
  assert.equal(f.requests.filter(request => request.action === 'begin').length, 2);
  f.reply({ action: 'fallback', code: 'cancelled' });
  assert.equal(await next, 'native-get');
});

for (const [code, name] of [['excludedCredential', 'InvalidStateError'], ['invalidOrigin', 'SecurityError'], ['rpIdMismatch', 'SecurityError']]) {
  test(`${code} returns the WebAuthn exception without native fallback`, async () => {
    const f = fixture(), pending = f.credentials.get(options());
    f.reply({ action: 'reject', code, exception: name });
    await assert.rejects(pending, { name });
    assert.equal(f.native.length, 0);
  });
}

for (const code of ['unavailable', 'unpaired', 'noMatchingCredential']) {
  test(`${code} permits pre-wake native registration fallback`, async () => {
    const f = fixture(), value = options();
    Object.assign(value.publicKey, { rp: { name: 'Synthetic' }, user: { id: Uint8Array.of(8), name: 'user' },
      pubKeyCredParams: [{ type: 'public-key', alg: -7 }] });
    const pending = f.credentials.create(value);
    f.reply({ action: 'fallback', code });
    assert.equal(await pending, 'native-create');
    assert.equal(f.native.length, 1);
  });
}

test('timeout rejects with NotAllowedError without native fallback', async () => {
  const f = fixture(), value = options();
  value.publicKey.timeout = 5;
  const pending = f.credentials.get(value);
  await assert.rejects(pending, { name: 'NotAllowedError' });
  assert.equal(f.native.length, 0);
  assert.equal(f.requests.at(-1).action, 'cancel');
});

test('pagehide aborts an in-flight request and releases the next operation', async () => {
  const f = fixture(), pending = f.credentials.get(options());
  f.window.dispatchEvent(new Event('pagehide')); await assert.rejects(pending, { name: 'AbortError' });
  assert.equal(await f.credentials.get(options()), 'native-get');
});

test('passkey_page uses random 128-bit IDs and resists post-load global and prototype pollution', async () => {
  const f = fixture();
  vm.runInContext(`
    JSON.parse = () => { throw new Error('poisoned JSON.parse'); };
    JSON.stringify = () => { throw new Error('poisoned JSON.stringify'); };
    Object.keys = () => { throw new Error('poisoned Object.keys'); };
    Object.entries = () => { throw new Error('poisoned Object.entries'); };
    Object.assign = () => { throw new Error('poisoned Object.assign'); };
    Object.create = () => { throw new Error('poisoned Object.create'); };
    Object.defineProperty = () => { throw new Error('poisoned Object.defineProperty'); };
    Array.prototype.map = () => { throw new Error('poisoned Array.map'); };
    Array.prototype.every = () => { throw new Error('poisoned Array.every'); };
    Array.prototype.slice = () => { throw new Error('poisoned Array.slice'); };
    Array.prototype[Symbol.iterator] = () => { throw new Error('poisoned Array iterator'); };
    Uint8Array.prototype[Symbol.iterator] = () => { throw new Error('poisoned Uint8Array iterator'); };
    RegExp.prototype[Symbol.replace] = () => { throw new Error('poisoned RegExp replace'); };
    Function.prototype.call = () => { throw new Error('poisoned Function.call'); };
    ArrayBuffer.isView = () => { throw new Error('poisoned isView'); };
    globalThis.atob = () => { throw new Error('poisoned atob'); };
    globalThis.btoa = () => { throw new Error('poisoned btoa'); };
    globalThis.Uint8Array = function() { throw new Error('poisoned Uint8Array'); };
    globalThis.Promise = function() { throw new Error('poisoned Promise'); };
    globalThis.DOMException = function() { throw new Error('poisoned DOMException'); };
    globalThis.setTimeout = () => { throw new Error('poisoned setTimeout'); };
    globalThis.clearTimeout = () => { throw new Error('poisoned clearTimeout'); };
  `, f.ctx);

  const first = f.credentials.get(options());
  const firstId = f.requests[0].id;
  assert.match(firstId, /^[0-9a-f]{32}$/);
  assert.equal(f.requests[0].channel, f.channel);
  const data = assertion();
  f.reply({ action: 'result', responseJson: JSON.stringify(data) });
  const result = await first;
  assert.ok(result instanceof f.PublicKeyCredential);
  assert.deepEqual(Buffer.from(result.response.signature), Buffer.from([4]));

  const value = options();
  delete value.publicKey.rpId;
  Object.assign(value.publicKey, {
    rp: { name: 'Synthetic' },
    user: { id: Uint8Array.of(8), name: 'user' },
    pubKeyCredParams: [{ type: 'public-key', alg: -7 }],
    extensions: { credProps: true },
  });
  const second = f.credentials.create(value);
  const secondId = f.requests[1].id;
  assert.match(secondId, /^[0-9a-f]{32}$/);
  assert.notEqual(secondId, firstId);
  f.reply({
    action: 'result',
    responseJson: JSON.stringify({
      ...assertion(),
      response: {
        clientDataJSON: b64([2]),
        attestationObject: b64([3]),
        authenticatorData: b64([4]),
        publicKey: b64([5]),
        publicKeyAlgorithm: -7,
        transports: ['internal'],
      },
      clientExtensionResults: { credProps: { rk: true } },
    }),
  });
  const created = await second;
  assert.ok(created.response instanceof f.AuthenticatorAttestationResponse);
  const transports = created.response.getTransports();
  assert.equal(transports.length, 1);
  assert.equal(transports[0], 'internal');
});
