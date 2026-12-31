import test from 'node:test';
import assert from 'node:assert/strict';
import {
  framePath,
  frameTargetOptions,
  isFirefoxRuntime,
  isFrameActive,
  resolveSenderContextDetailed,
  syntheticDocumentId,
} from '../broker_context.mjs';
import { AutofillBroker } from '../broker.mjs';
import { createRouter } from '../router.mjs';
import { isTrustedExtensionOrigin } from '../crypto/identity.mjs';
import { initTestProtocol } from './helpers/wasm.mjs';

await initTestProtocol();

function firefoxBrowserMock(pageUrl = 'https://portal.example.test/login') {
  const sent = [];
  const runtime = {
    id: 'keeva@taicheng.tech',
    getURL: (p = '') => `moz-extension://12345678-1234-4123-8123-123456789abc/${p}`,
  };
  const browser = {
    runtime,
    storage: {
      local: {
        // Firefox MV3 does not implement storage.local.setAccessLevel.
        get: async () => ({ appearance: {} }),
        set: async () => {},
      },
    },
    tabs: {
      query: async () => [{ id: 12 }],
      get: async () => ({ id: 12, active: true, windowId: 1 }),
      sendMessage: async (tabId, msg, opts) => {
        sent.push({ tabId, msg, opts });
        if (msg.op === 'describe') return { supported: true, focused: true };
        if (msg.op === 'validate') return { valid: true };
        if (msg.op === 'attest') {
          return {
            origin: new URL(pageUrl).origin,
            url: pageUrl,
            frameId: opts?.frameId ?? 0,
            documentId: undefined,
          };
        }
        return { status: 'ready' };
      },
    },
    webNavigation: {
      // Firefox frames omit documentId and documentLifecycle.
      getFrame: async ({ frameId }) => ({ frameId, url: pageUrl }),
      getAllFrames: async () => [{ frameId: 0, url: pageUrl }],
    },
  };
  return { browser, sent };
}

test('Firefox runtime synthesizes documentId, targets by frameId, and treats active URL frames as active', async () => {
  const { browser, sent } = firefoxBrowserMock('https://portal.example.test/login');
  assert.equal(isFirefoxRuntime(browser), true);
  assert.equal(isFrameActive(browser, { frameId: 0, url: 'https://portal.example.test/login' }), true);
  assert.deepEqual(
    frameTargetOptions(browser, { frameId: 0, documentId: 'ff:12:0:https://portal.example.test' }),
    { frameId: 0 },
  );

  const sender = {
    id: browser.runtime.id,
    tab: { id: 12 },
    frameId: 0,
    url: 'https://portal.example.test/login',
    // Firefox may omit documentId and origin.
  };
  const resolved = await resolveSenderContextDetailed(browser, sender);
  assert.equal(resolved.reason, null);
  assert.deepEqual(resolved.context, {
    tabId: 12,
    frameId: 0,
    documentId: syntheticDocumentId(12, 0, 'https://portal.example.test'),
    topDocumentId: syntheticDocumentId(12, 0, 'https://portal.example.test'),
    frameOrigin: 'https://portal.example.test',
    topOrigin: 'https://portal.example.test',
    framePath: '/login',
  });

  // Router delivers popup commands via { frameId } on Firefox rather than { documentId }.
  const channel = {
    state: { status: 'ready' },
    connect: async () => ({ status: 'ready' }),
    request: async ({ requestId }) => ({
      requestId,
      type: 'candidates',
      items: [{ entryToken: 'tok-1', title: 'Portal', username: 'alice', hasTotp: false, matchLevel: 'host' }],
    }),
  };
  const broker = new AutofillBroker(browser, channel);
  const router = createRouter(browser, broker, channel, async () => ({}));
  const popupSender = { id: browser.runtime.id, url: browser.runtime.getURL('popup.html') };
  const reply = await router.message({ action: 'popup', op: 'open', contextKey: 'ff-ctx' }, popupSender);
  assert.equal(reply.status, 'ready');
  assert.equal(framePath('https://corp.example.test/oa/login?token=secret#frag'), '/oa/login');
  assert.equal(framePath('https://corp.example.test'), '/');
  assert.equal(framePath('file:///etc/passwd'), null);
  assert.ok(sent.every((call) => call.opts && Object.hasOwn(call.opts, 'frameId') && !Object.hasOwn(call.opts, 'documentId')));
});

test('Firefox WebCredentialBroker offer and direct commit complete end-to-end without documentId', async () => {
  const pageUrl = 'https://portal.example.test/change-password';
  const { browser } = firefoxBrowserMock(pageUrl);
  const channelCalls = [];
  const channel = {
    state: { status: 'ready' },
    connect: async () => ({ status: 'ready' }),
    webCredentialCheck: async (payload) => {
      channelCalls.push({ op: 'check', payload });
      return {
        requestId: payload.requestId,
        type: 'webCredentialOffer',
        action: 'update',
        suggestedTitle: 'Portal',
        suggestedEntryToken: 'ent-tok-1',
        prefillTitle: 'portal.example.test',
        entries: [
          {
            entryToken: 'ent-tok-1',
            title: 'Portal',
            username: 'alice@example.test',
            matchLevel: 'host',
            sameUsername: true,
          },
        ],
      };
    },
    webCredentialCommit: async (payload) => {
      channelCalls.push({ op: 'commit', payload });
      return { requestId: payload.requestId, type: 'webCredentialSaved', mode: 'updated' };
    },
  };
  const broker = new AutofillBroker(browser, channel);
  const sender = {
    id: browser.runtime.id,
    tab: { id: 12 },
    frameId: 0,
    url: pageUrl,
  };
  const offered = await broker.offerWebCredential(sender, {
    kind: 'changePassword',
    username: 'alice@example.test',
    currentPassword: 'old-synthetic-password',
    password: 'new-synthetic-password',
  });
  assert.equal(offered.status, 'offer');
  assert.equal(offered.action, 'update');
  assert.equal(offered.suggestedEntryToken, 'ent-tok-1');

  const committed = await broker.commitWebCredential(sender, {
    offerId: offered.offerId,
    targetMode: 'existing',
    entryToken: 'ent-tok-1',
  });
  assert.equal(committed.status, 'saved');
  assert.equal(committed.mode, 'updated');
  assert.equal(channelCalls.length, 2);
  assert.equal(channelCalls[1].op, 'commit');
  assert.equal(channelCalls[1].payload.entryToken, 'ent-tok-1');
});

test('isTrustedExtensionOrigin accepts matching chrome-extension and moz-extension origins and rejects mismatches', () => {
  const ffRuntime = {
    id: 'keeva@taicheng.tech',
    getURL: (p = '') => `moz-extension://12345678-1234-4123-8123-123456789abc/${p}`,
  };
  assert.equal(
    isTrustedExtensionOrigin(ffRuntime, {
      protocol: 'moz-extension:',
      origin: 'moz-extension://12345678-1234-4123-8123-123456789abc',
    }),
    true,
  );
  assert.equal(
    isTrustedExtensionOrigin(ffRuntime, {
      protocol: 'moz-extension:',
      origin: 'moz-extension://ffffffff-ffff-4fff-8fff-ffffffffffff',
    }),
    false,
  );
  assert.equal(
    isTrustedExtensionOrigin(
      { id: 'ilbggiplepcnckedpafmnenhdgjobpab' },
      { protocol: 'chrome-extension:', origin: 'chrome-extension://ilbggiplepcnckedpafmnenhdgjobpab' },
    ),
    true,
  );
  assert.equal(
    isTrustedExtensionOrigin(ffRuntime, { protocol: 'https:', origin: 'https://example.test' }),
    false,
  );
});

test('passkey_bridge uses cloneInto for Firefox MAIN-world CustomEvent details when available', async () => {
  const fs = await import('node:fs');
  const vm = await import('node:vm');
  const source = fs.readFileSync(new URL('../passkey_bridge.js', import.meta.url), 'utf8');
  const cloned = [];
  const dispatched = [];
  const win = {};
  const doc = {
    defaultView: win,
    dispatchEvent(ev) { dispatched.push(ev); return true; },
  };
  const ctx = {
    globalThis: {},
    document: doc,
    window: win,
    EventTarget: { prototype: { addEventListener() {} } },
    CustomEvent: class CustomEvent { constructor(type, init) { this.type = type; this.detail = init?.detail; } },
    Uint8Array,
    TextEncoder,
    crypto: globalThis.crypto,
    cloneInto(data, targetWin) {
      assert.equal(targetWin, win);
      const copy = structuredClone(data);
      cloned.push(copy);
      return copy;
    },
    chrome: { runtime: { connect() { throw new Error('unused'); } } },
  };
  ctx.globalThis = ctx;
  vm.runInNewContext(source, ctx);
  assert.ok(cloned.length >= 1, 'expected cloneInto to be called for keeva-passkey-ready');
  assert.equal(dispatched[0].type, 'keeva-passkey-ready');
  assert.match(dispatched[0].detail.channel, /^[0-9a-f]{32}$/);
});
