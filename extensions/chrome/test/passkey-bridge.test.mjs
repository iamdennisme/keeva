import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFile } from 'node:fs/promises';
import { webcrypto } from 'node:crypto';
import { createChromeI18n } from './helpers/i18n.mjs';
const source = await readFile(new URL('../passkey_bridge.js', import.meta.url), 'utf8');
class Node {
  constructor(tag) { this.tag = tag; this.children = []; this.listeners = {}; this.attributes = {}; }
  appendChild(node) { node.parent = this; this.children.push(node); }
  replaceChildren() { this.children = []; }
  remove() { if (this.parent) this.parent.children = this.parent.children.filter(node => node !== this); }
  attachShadow(options) { this.shadowMode = options.mode; this.root = new Node('shadow'); return this.root; }
  get shadowRoot() { return null; }
  setAttribute(key, value) { this.attributes[key] = value; }
  addEventListener(type, listener) { (this.listeners[type] ??= []).push(listener); }
  click(trusted) { for (const listener of this.listeners.click ?? []) listener({ isTrusted: trusted }); }
  set innerHTML(_) { throw new Error('HTML injection forbidden'); }
}
function fixture(rootExists = true, pingFirst = false) {
  const document = new EventTarget(), window = new EventTarget(), ports = [], responses = [], ready = [];
  let channel = null;
  document.documentElement = rootExists ? new Node('html') : null;
  document.createElement = tag => new Node(tag);
  document.addEventListener('keeva-passkey-ready', event => {
    ready.push(event.detail?.channel);
    if (!channel && event.detail?.channel) {
      channel = event.detail.channel;
      document.addEventListener(`keeva-passkey-response:${channel}`, ev => responses.push(ev.detail));
    }
  });
  if (pingFirst) document.dispatchEvent(new CustomEvent('keeva-passkey-ping'));
  const chrome = { i18n: createChromeI18n('zh_CN'), runtime: { connect(options) {
    assert.equal(options.name, 'keeva-passkey');
    const callbacks = {}, port = { sent: [], callbacks, disconnected: false,
      onMessage: { addListener(fn) { callbacks.message = fn; } },
      onDisconnect: { addListener(fn) { callbacks.disconnect = fn; } },
      postMessage(message) { this.sent.push(message); }, disconnect() { this.disconnected = true; callbacks.disconnect?.(); } };
    ports.push(port); return port;
  } } };
  vm.runInNewContext(source, { document, window, chrome, CustomEvent, EventTarget, TextEncoder, crypto: webcrypto,
    location: { origin: 'https://example.com', hostname: 'example.com' } });
  const send = detail => document.dispatchEvent(new CustomEvent(`keeva-passkey-request:${channel}`, { detail: { channel, ...detail } }));
  const sendStatic = detail => document.dispatchEvent(new CustomEvent('keeva-passkey-request', { detail }));
  const begin = () => send({ id: 'page-id', action: 'begin', kind: 'assert', requestJson: '{"rpId":"example.com"}' });
  return { document, window, ports, responses, ready, send, sendStatic, begin,
    get channel() { return channel; },
    status(view) { ports.at(-1).callbacks.message({ action: 'passkeyStatus', view }); } };
}
function all(node) { return [node, ...node.children.flatMap(all)]; }
function buttons(f) { return all(f.document.documentElement.children[0].root).filter(node => node.tag === 'button'); }

test('ready and ping work without a nonce or injection order assumption', () => {
  for (const first of [false, true]) {
    const f = fixture(true, first); assert.equal(f.ready.length, 1);
    f.document.dispatchEvent(new CustomEvent('keeva-passkey-ping')); assert.equal(f.ready.length, 2);
  }
});

test('closed chooser keeps tokens isolated and rejects synthetic clicks and MAIN sign', () => {
  const f = fixture();
  f.send({ id: 'forged', action: 'sign', entryToken: 'hidden-token' }); assert.equal(f.ports.length, 0);
  f.begin(); const port = f.ports[0], host = f.document.documentElement.children[0];
  assert.equal(host.shadowMode, 'closed'); assert.equal(host.shadowRoot, null);
  f.status({ status: 'passkeyCandidates', rpId: 'example.com', origin: 'https://example.com',
    items: [{ entryToken: 'hidden-token', entryTitle: '<script>bad()</script>', username: '<img src=x>' }] });
  const candidate = buttons(f).find(node => node.textContent === '<img src=x>');
  assert.ok(candidate);
  candidate.click(false); assert.equal(port.sent.length, 1);
  assert.equal(f.responses.length, 0);
  candidate.click(true); assert.equal(port.sent.at(-1).op, 'sign');
  assert.equal(port.sent.at(-1).entryToken, 'hidden-token');
  assert.equal(JSON.stringify(f.responses).includes('hidden-token'), false);
});

test('unlock and close cancel require trusted closed-shadow actions with no manual fallback button', () => {
  const f = fixture(); f.begin(); f.status({ status: 'locked' });
  assert.equal(buttons(f).some(node => node.textContent.includes('浏览器或安全密钥')), false);
  const unlock = buttons(f).find(node => node.textContent === '打开 Keeva');
  assert.ok(unlock);
  unlock.click(false); assert.equal(f.ports[0].sent.length, 1);
  unlock.click(true); assert.equal(f.ports[0].sent.at(-1).op, 'unlock');
  const close = buttons(f).find(node => node.attributes['aria-label'] === '关闭');
  assert.ok(close);
  close.click(false); assert.equal(f.responses.length, 0);
  close.click(true);
  assert.equal(f.responses[0].action, 'reject');
  assert.equal(f.responses[0].code, 'cancelled');
  assert.equal(f.responses[0].exception, 'NotAllowedError');
  assert.equal(f.ports[0].sent.at(-1).op, 'cancel'); assert.equal(f.ports[0].disconnected, true);
});

test('unengaged close cancels with fallback disposition', () => {
  const f = fixture(); f.begin();
  const close = buttons(f).find(node => node.attributes['aria-label'] === '关闭');
  assert.ok(close);
  close.click(true);
  assert.equal(f.responses[0].action, 'fallback');
  assert.equal(f.responses[0].code, 'cancelled');
  assert.equal(f.ports[0].sent.at(-1).op, 'cancel');
  assert.equal(f.ports[0].disconnected, true);
});

test('only authenticated terminal response JSON reaches MAIN', () => {
  const f = fixture(); f.begin();
  f.status({ status: 'passkeyCreatePending', code: 'busy' }); assert.equal(f.responses.length, 0);
  f.status({ status: 'passkeyCreated', responseJson: '{"id":"synthetic"}' });
  assert.equal(f.responses.length, 1); assert.equal(f.responses[0].action, 'result');
  assert.equal(f.responses[0].responseJson, '{"id":"synthetic"}');
  assert.equal(f.ports[0].disconnected, true);
});

test('document-start without body/root defers chooser while binding the port', () => {
  const f = fixture(false); f.begin(); assert.equal(f.ports[0].sent[0].op, 'begin');
  f.document.documentElement = new Node('html');
  f.document.dispatchEvent(new Event('DOMContentLoaded'));
  assert.equal(f.document.documentElement.children[0].shadowMode, 'closed');
});

test('pageshow announces bridge readiness after pagehide cleanup', () => {
  const f = fixture(); f.begin();
  f.window.dispatchEvent(new Event('pagehide'));
  f.window.dispatchEvent(new Event('pageshow'));
  assert.equal(f.ready.length, 2);
  assert.equal(f.document.documentElement.children.length, 0);
});

test('abort, pagehide and port loss clean the chooser and reject late status', () => {
  for (const reason of ['cancel', 'pagehide', 'disconnect']) {
    const f = fixture(); f.begin();
    if (reason === 'cancel') f.send({ id: 'page-id', action: 'cancel' });
    else if (reason === 'pagehide') f.window.dispatchEvent(new Event('pagehide'));
    else f.ports[0].callbacks.disconnect();
    const count = f.responses.length;
    assert.equal(f.document.documentElement.children.length, 0);
    f.status({ status: 'passkeySigned', responseJson: '{}' }); assert.equal(f.responses.length, count);
  }
});

test('bridge enforces UTF-8 byte-length limits for multi-byte requestJson and id', () => {
  const f = fixture();
  const maxCjk = '测'.repeat(21839); // 21839 * 3 = 65517 <= 65519
  const overCjk = '测'.repeat(21840); // 21840 * 3 = 65520 > 65519
  const overEmoji = '🔐'.repeat(16380); // 16380 * 4 = 65520 > 65519
  assert.ok(overCjk.length < 65519 && overEmoji.length < 65519);

  f.send({ id: 'over-cjk', action: 'begin', kind: 'assert', requestJson: overCjk });
  assert.equal(f.ports.length, 0);
  assert.deepEqual({ ...f.responses.at(-1) }, { channel: f.channel, id: 'over-cjk', action: 'fallback', code: 'invalidRequest' });

  f.send({ id: 'over-emoji', action: 'begin', kind: 'assert', requestJson: overEmoji });
  assert.equal(f.ports.length, 0);
  assert.deepEqual({ ...f.responses.at(-1) }, { channel: f.channel, id: 'over-emoji', action: 'fallback', code: 'invalidRequest' });

  f.send({ id: '测'.repeat(22), action: 'begin', kind: 'assert', requestJson: '{}' }); // 66 UTF-8 bytes > 64
  assert.equal(f.ports.length, 0);

  f.send({ id: 'ok-cjk', action: 'begin', kind: 'assert', requestJson: maxCjk });
  assert.equal(f.ports.length, 1);
  assert.equal(f.ports[0].sent[0].op, 'begin');
});

test('bridge forwards WASM-derived reject vs fallback error dispositions faithfully', () => {
  const f1 = fixture();
  f1.begin();
  f1.status({ status: 'error', code: 'invalidOrigin', disposition: 'reject', exception: 'SecurityError' });
  assert.deepEqual({ ...f1.responses.at(-1) }, {
    channel: f1.channel,
    id: 'page-id',
    action: 'reject',
    code: 'invalidOrigin',
    exception: 'SecurityError',
  });

  const f2 = fixture();
  f2.begin();
  f2.status({ status: 'error', code: 'unavailable', disposition: 'fallback' });
  assert.deepEqual({ ...f2.responses.at(-1) }, {
    channel: f2.channel,
    id: 'page-id',
    action: 'fallback',
    code: 'unavailable',
  });

  const f3 = fixture();
  f3.begin();
  f3.status({ status: 'error', code: 'saveFailed' });
  assert.deepEqual({ ...f3.responses.at(-1) }, {
    channel: f3.channel,
    id: 'page-id',
    action: 'reject',
    code: 'saveFailed',
  });

  const f4 = fixture();
  f4.begin();
  f4.status({ status: 'passkeyCreatePending' });
  f4.ports[0].callbacks.disconnect();
  assert.deepEqual({ ...f4.responses.at(-1) }, {
    channel: f4.channel,
    id: 'page-id',
    action: 'reject',
    code: 'cancelled',
    exception: 'NotAllowedError',
  });

  const f5 = fixture();
  f5.begin();
  f5.status({ status: 'locked' });
  f5.status({ status: 'error', code: 'unavailable', disposition: 'fallback' });
  assert.deepEqual({ ...f5.responses.at(-1) }, {
    channel: f5.channel,
    id: 'page-id',
    action: 'reject',
    code: 'unavailable',
  });
});

test('bridge uses random channel event names and ignores static un-channelled requests', () => {
  const f = fixture();
  assert.match(f.channel, /^[0-9a-f]{32}$/);
  f.sendStatic({ id: 'spoof', action: 'begin', kind: 'assert', requestJson: '{"rpId":"example.com"}' });
  assert.equal(f.ports.length, 0);
  f.document.dispatchEvent(new CustomEvent(`keeva-passkey-request:${f.channel}`, {
    detail: { channel: 'wrong', id: 'spoof', action: 'begin', kind: 'assert', requestJson: '{"rpId":"example.com"}' },
  }));
  assert.equal(f.ports.length, 0);
});

test('D6 inline passkeyCreateReady requires trusted save click and cancels with NotAllowedError', () => {
  const f = fixture();
  f.begin();
  f.status({ status: 'passkeyCreateReady', rpId: 'example.com', origin: 'https://example.com', username: 'alice' });
  const save = buttons(f).find(node => node.textContent === '保存');
  assert.ok(save);
  save.click(false);
  assert.equal(f.ports[0].sent.length, 1);
  save.click(true);
  assert.equal(f.ports[0].sent.at(-1).op, 'createConfirm');

  const f2 = fixture();
  f2.begin();
  f2.status({ status: 'passkeyCreateReady', rpId: 'example.com', origin: 'https://example.com', username: 'alice' });
  const close = buttons(f2).find(node => node.attributes['aria-label'] === '关闭');
  close.click(true);
  assert.equal(f2.responses.at(-1).action, 'reject');
  assert.equal(f2.responses.at(-1).exception, 'NotAllowedError');
});

test('D5 conditional API exposes candidates silently, refreshes dormant port after expired, and signs', async () => {
  const document = new EventTarget(), window = new EventTarget(), ports = [], responses = [];
  let channel = null;
  document.documentElement = new Node('html');
  document.createElement = tag => new Node(tag);
  document.addEventListener('keeva-passkey-ready', event => {
    if (!channel && event.detail?.channel) {
      channel = event.detail.channel;
      document.addEventListener(`keeva-passkey-response:${channel}`, ev => responses.push(ev.detail));
    }
  });
  const chrome = { runtime: { connect() {
    const callbacks = {}, port = { sent: [], callbacks, disconnected: false,
      onMessage: { addListener(fn) { callbacks.message = fn; } },
      onDisconnect: { addListener(fn) { callbacks.disconnect = fn; } },
      postMessage(message) { this.sent.push(message); },
      disconnect() { this.disconnected = true; callbacks.disconnect?.(); } };
    ports.push(port); return port;
  } } };
  const ctx = { document, window, chrome, CustomEvent, EventTarget, TextEncoder, crypto: webcrypto,
    location: { origin: 'https://example.com', hostname: 'example.com' } };
  vm.runInNewContext(source, ctx);
  const cond = ctx.KeevaPasskeyConditional;
  assert.equal(cond.isAvailable(), false);

  document.dispatchEvent(new CustomEvent(`keeva-passkey-request:${channel}`, {
    detail: { channel, id: 'cond-1', action: 'conditionalBegin', kind: 'assert', requestJson: '{"rpId":"example.com"}' },
  }));
  assert.equal(document.documentElement.children.length, 0, 'conditional must not mount modal UI');
  ports[0].callbacks.message({ action: 'passkeyStatus', view: {
    status: 'passkeyCandidates', rpId: 'example.com', origin: 'https://example.com',
    items: [{ entryToken: 'tok-a', entryTitle: 'Example', username: 'alice' }],
  } });
  assert.equal(cond.isAvailable(), true);

  // Port expires after 60s before user picks a passkey -> stays dormant without falling back.
  ports[0].callbacks.message({ action: 'passkeyStatus', view: { status: 'error', code: 'expired' } });
  assert.equal(responses.length, 0);
  assert.equal(cond.isAvailable(), true);

  // Signing refreshes a fresh port silently and posts the new token.
  const signPromise = cond.sign('tok-a');
  assert.equal(ports.length, 2);
  ports[1].callbacks.message({ action: 'passkeyStatus', view: {
    status: 'passkeyCandidates', rpId: 'example.com', origin: 'https://example.com',
    items: [{ entryToken: 'tok-b', entryTitle: 'Example', username: 'alice' }],
  } });
  await Promise.resolve();
  assert.equal(ports[1].sent.at(-1).op, 'sign');
  assert.equal(ports[1].sent.at(-1).entryToken, 'tok-b');
  ports[1].callbacks.message({ action: 'passkeyStatus', view: { status: 'passkeySigned', responseJson: '{"id":"ok"}' } });
  assert.deepEqual({ ...(await signPromise) }, { status: 'filled' });
  assert.equal(responses.at(-1).action, 'result');
  assert.equal(cond.isAvailable(), false);
});

test('D5 conditional falls back silently when locked or empty', () => {
  const document = new EventTarget(), window = new EventTarget(), ports = [], responses = [];
  let channel = null;
  document.documentElement = new Node('html');
  document.createElement = tag => new Node(tag);
  document.addEventListener('keeva-passkey-ready', event => {
    if (!channel && event.detail?.channel) {
      channel = event.detail.channel;
      document.addEventListener(`keeva-passkey-response:${channel}`, ev => responses.push(ev.detail));
    }
  });
  const chrome = { runtime: { connect() {
    const callbacks = {}, port = { sent: [], callbacks, disconnected: false,
      onMessage: { addListener(fn) { callbacks.message = fn; } },
      onDisconnect: { addListener(fn) { callbacks.disconnect = fn; } },
      postMessage(message) { this.sent.push(message); },
      disconnect() { this.disconnected = true; callbacks.disconnect?.(); } };
    ports.push(port); return port;
  } } };
  const ctx = { document, window, chrome, CustomEvent, EventTarget, TextEncoder, crypto: webcrypto,
    location: { origin: 'https://example.com', hostname: 'example.com' } };
  vm.runInNewContext(source, ctx);
  document.dispatchEvent(new CustomEvent(`keeva-passkey-request:${channel}`, {
    detail: { channel, id: 'cond-lock', action: 'conditionalBegin', kind: 'assert', requestJson: '{"rpId":"example.com"}' },
  }));
  ports[0].callbacks.message({ action: 'passkeyStatus', view: { status: 'locked' } });
  assert.equal(responses.at(-1).action, 'fallback');
  assert.equal(ctx.KeevaPasskeyConditional.isAvailable(), false);
});

test('synchronous port.postMessage throw on candidate, unlock, or inline save click cleans chooser and rejects', () => {
  for (const [status, label] of [
    [{ status: 'passkeyCandidates', rpId: 'example.com', origin: 'https://example.com', items: [{ entryToken: 'tok', username: 'alice' }] }, 'alice'],
    [{ status: 'locked' }, '打开 Keeva'],
    [{ status: 'passkeyCreateReady', rpId: 'example.com', origin: 'https://example.com', username: 'alice' }, '保存'],
  ]) {
    const f = fixture();
    f.begin();
    f.status(status);
    f.ports[0].postMessage = () => { throw new Error('Extension context invalidated.'); };
    const actionBtn = buttons(f).find(node => node.textContent === label);
    assert.ok(actionBtn, `missing button ${label}`);
    assert.doesNotThrow(() => actionBtn.click(true));
    assert.equal(f.document.documentElement.children.length, 0);
    assert.deepEqual({ ...f.responses.at(-1) }, {
      channel: f.channel,
      id: 'page-id',
      action: 'reject',
      code: 'cancelled',
      exception: 'NotAllowedError',
    });
  }
});
