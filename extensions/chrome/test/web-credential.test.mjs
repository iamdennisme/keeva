import test from 'node:test';
import assert from 'node:assert/strict';
import { setImmediate as flush } from 'node:timers/promises';
import { AutofillBroker } from '../broker.mjs';
import { createRouter } from '../router.mjs';
import { EncryptedConnection } from '../crypto/connection.mjs';
import { requiredRequestCapabilities } from '../crypto/codec.mjs';
import { initTestProtocol, installWasmFetch } from './helpers/wasm.mjs';

await initTestProtocol();
installWasmFetch();

const reqId = (n) => Buffer.alloc(16, n).toString('base64url');

function makeConnection(capabilities = 255) {
  const sent = [];
  const events = [];
  const conn = new EncryptedConnection({
    noise: {
      write: (bytes) => bytes.slice(),
      read: (bytes) => bytes.slice(),
    },
    identity: { privateKey: new Uint8Array(32), pin: new Uint8Array(32) },
    pair: false,
    send: (frame) => sent.push(frame),
    savePin: async () => {},
    onState: () => {},
    onEvent: (event) => events.push(event),
  });
  conn.phase = 'ready';
  conn.capabilities = capabilities;
  const payloadOf = (frame) => JSON.parse(Buffer.from(frame.body, 'base64url').toString('utf8'));
  const receiveControl = (msg) =>
    conn.receive({
      v: 1,
      kind: 'transport',
      body: Buffer.from(JSON.stringify(msg), 'utf8').toString('base64url'),
    });
  return { conn, sent, events, payloadOf, receiveControl };
}

function brokerFixture() {
  let serial = 0;
  const top = {
    frameId: 0,
    documentId: 'doc-password',
    documentLifecycle: 'active',
    url: 'https://fixture.test/settings/password',
  };
  const sender = {
    id: 'extension',
    tab: { id: 7 },
    frameId: 0,
    documentId: top.documentId,
    origin: 'https://fixture.test',
    url: top.url,
  };
  const calls = [];
  const prompts = [];
  let finishSave;
  const savedPromise = () =>
    new Promise((resolve) => {
      finishSave = resolve;
    });
  let activeId;
  const channel = {
    state: { status: 'ready' },
    connect: async (opts) => {
      calls.push({ op: 'connect', opts });
      return channel.state;
    },
    webCredentialCheck: async (payload) => {
      calls.push({ op: 'check', payload });
      return {
        type: 'webCredentialOffer',
        requestId: payload.requestId,
        action: 'update',
        suggestedTitle: 'Fixture Account',
      };
    },
    webCredentialBegin: async (payload) => {
      calls.push({ op: 'begin', payload });
      activeId = payload.requestId;
      return { type: 'webCredentialPending', requestId: activeId };
    },
    webCredentialUnlock: async (payload) => {
      calls.push({ op: 'unlock', payload });
      return { type: 'webCredentialPending', requestId: payload.requestId };
    },
    webCredentialCancel: async (id) => {
      calls.push({ op: 'cancel', requestId: id });
    },
    awaitWebCredential: async () => savedPromise(),
  };
  const browser = {
    runtime: { id: 'extension', getURL: (p) => `chrome-extension://extension/${p}` },
    tabs: {
      get: async () => ({ id: 7, active: true, url: top.url }),
      sendMessage: async (tabId, message, options) => {
        if (message.action === 'webCredentialPrompt') {
          prompts.push({ tabId, view: message.view, options });
          return {};
        }
        if (message.action === 'document' && message.op === 'attest') {
          if (options?.documentId === top.documentId) {
            return {
              origin: new URL(top.url).origin,
              url: top.url,
              documentId: top.documentId,
              frameId: 0,
            };
          }
          return null;
        }
        return {};
      },
    },
    webNavigation: {
      getFrame: async () => top,
    },
  };
  const broker = new AutofillBroker(browser, channel);
  broker.webCredentialBroker.makeRequestId = () => reqId(++serial);
  return {
    broker,
    browser,
    channel,
    top,
    sender,
    calls,
    prompts,
    completeSave: (reply) => finishSave({ requestId: activeId, ...reply }),
  };
}

test('EncryptedConnection wires webCredentialCheck, Begin, Unlock, Cancel, awaitWebCredential and capability bit 128', async () => {
  for (const type of ['webCredentialCheck', 'webCredentialBegin', 'webCredentialUnlock', 'webCredentialCancel']) {
    assert.equal(requiredRequestCapabilities({ type }), 128);
  }
  const ctx = {
    tabId: 7,
    frameId: 0,
    topDocumentId: 'doc-1',
    documentId: 'doc-1',
    frameOrigin: 'https://example.test',
    topOrigin: 'https://example.test',
  };
  const basePayload = {
    requestId: reqId(1),
    context: ctx,
    pageUrl: 'https://example.test/password',
    kind: 'changePassword',
    username: 'alice@example.test',
    password: 'synthetic-new-password',
    currentPassword: 'synthetic-old-password',
  };

  // Legacy peer without bit 128 returns unsupported without sending anything.
  {
    const f = makeConnection(127);
    assert.deepEqual(await f.conn.webCredentialCheck(basePayload), {
      type: 'error',
      requestId: basePayload.requestId,
      code: 'unsupported',
    });
    assert.deepEqual(await f.conn.webCredentialBegin(basePayload), {
      type: 'error',
      requestId: basePayload.requestId,
      code: 'unsupported',
    });
    assert.equal(f.sent.length, 0);
    f.conn.close();
  }

  // Full check -> begin (locked) -> unlock (pending) -> invalidate(preserveRequestId) -> saved.
  {
    const f = makeConnection(255);
    const checkP = f.conn.webCredentialCheck(basePayload);
    assert.equal(f.payloadOf(f.sent.at(-1)).type, 'webCredentialCheck');
    await f.receiveControl({
      type: 'webCredentialOffer',
      requestId: basePayload.requestId,
      action: 'update',
      suggestedTitle: 'Example',
    });
    assert.deepEqual(await checkP, {
      type: 'webCredentialOffer',
      requestId: basePayload.requestId,
      action: 'update',
      suggestedTitle: 'Example',
    });

    const beginId = reqId(2);
    const beginP = f.conn.webCredentialBegin({ ...basePayload, requestId: beginId });
    assert.equal(f.payloadOf(f.sent.at(-1)).type, 'webCredentialBegin');
    await f.receiveControl({ type: 'locked', requestId: beginId });
    assert.deepEqual(await beginP, { type: 'locked', requestId: beginId });

    const unlockP = f.conn.webCredentialUnlock({ requestId: beginId, context: ctx });
    assert.equal(f.payloadOf(f.sent.at(-1)).type, 'webCredentialUnlock');
    await f.receiveControl({ type: 'webCredentialPending', requestId: beginId });
    assert.deepEqual(await unlockP, { type: 'webCredentialPending', requestId: beginId });

    const finalP = f.conn.awaitWebCredential(beginId);
    await f.receiveControl({ type: 'invalidate', preserveRequestId: beginId });
    assert.deepEqual(f.events.at(-1), { type: 'invalidate', preserveRequestId: beginId });
    await f.receiveControl({ type: 'webCredentialSaved', requestId: beginId, mode: 'updated' });
    assert.deepEqual(await finalP, { type: 'webCredentialSaved', requestId: beginId, mode: 'updated' });

    // Cancel sends webCredentialCancel.
    const cancelId = reqId(3);
    const cancelBeginP = f.conn.webCredentialBegin({ ...basePayload, requestId: cancelId });
    await f.receiveControl({ type: 'webCredentialPending', requestId: cancelId });
    await cancelBeginP;
    const waiting = f.conn.awaitWebCredential(cancelId);
    const rejected = assert.rejects(waiting, /Cancelled/);
    f.conn.webCredentialCancel(cancelId);
    await rejected;
    assert.deepEqual(f.payloadOf(f.sent.at(-1)), { type: 'webCredentialCancel', requestId: cancelId });
    f.conn.close();
  }
});

test('WebCredentialBroker handles check noop, update, and save offers cleanly in RAM', async () => {
  // 1. noop discards silently with no prompt pushed.
  {
    const f = brokerFixture();
    f.channel.webCredentialCheck = async (payload) => ({
      type: 'webCredentialOffer',
      requestId: payload.requestId,
      action: 'noop',
    });
    const res = await f.broker.offerWebCredential(f.sender, {
      kind: 'login',
      username: 'alice@fixture.test',
      password: 'synthetic-same-password',
      currentPassword: '',
    });
    assert.deepEqual(res, { status: 'noop' });
    assert.equal(f.prompts.length, 0);
    assert.equal(f.broker.webCredentialBroker.offers.size, 0);
  }

  // 2. update stores offer and pushes prompt with suggestedTitle.
  {
    const f = brokerFixture();
    const res = await f.broker.offerWebCredential(f.sender, {
      kind: 'changePassword',
      username: 'alice@fixture.test',
      password: 'synthetic-new-password',
      currentPassword: 'synthetic-old-password',
    });
    assert.equal(res.status, 'offer');
    assert.equal(res.action, 'update');
    assert.equal(res.suggestedTitle, 'Fixture Account');
    assert.equal(res.origin, 'https://fixture.test');
    assert.equal(Object.hasOwn(res, 'password'), false);
    assert.equal(f.prompts.length, 1);
    assert.deepEqual(f.prompts[0].options, { frameId: 0 });
    assert.equal(f.prompts[0].view.status, 'offer');
    f.broker.dismissWebCredential(f.sender, res.offerId);
  }

  // 3. save stores offer and pushes prompt.
  {
    const f = brokerFixture();
    f.channel.webCredentialCheck = async (payload) => ({
      type: 'webCredentialOffer',
      requestId: payload.requestId,
      action: 'save',
    });
    const res = await f.broker.offerWebCredential(f.sender, {
      kind: 'signup',
      username: 'new@fixture.test',
      password: 'synthetic-signup-password',
      currentPassword: '',
    });
    assert.equal(res.status, 'offer');
    assert.equal(res.action, 'save');
    assert.equal(f.prompts.at(-1).view.action, 'save');
    f.broker.dismissWebCredential(f.sender, res.offerId);
  }

  // 4. offline channel does not spam user.
  {
    const f = brokerFixture();
    f.channel.state = { status: 'offline' };
    const res = await f.broker.offerWebCredential(f.sender, {
      kind: 'signup',
      username: 'new@fixture.test',
      password: 'synthetic-signup-password',
      currentPassword: '',
    });
    assert.deepEqual(res, { status: 'offline' });
    assert.equal(f.prompts.length, 0);
    assert.equal(f.broker.webCredentialBroker.offers.size, 0);
  }
});

test('WebCredentialBroker handles locked -> unlock -> pending -> saved flow and clears secret RAM', async () => {
  const f = brokerFixture();
  f.channel.webCredentialCheck = async (payload) => ({
    type: 'locked',
    requestId: payload.requestId,
  });
  let req;
  f.channel.webCredentialBegin = async (payload) => {
    f.calls.push({ op: 'begin', payload });
    req = payload.requestId;
    return { type: 'locked', requestId: req };
  };
  f.channel.webCredentialUnlock = async (payload) => {
    f.calls.push({ op: 'unlock', payload });
    return { type: 'webCredentialPending', requestId: payload.requestId };
  };
  let resolveSaved;
  f.channel.awaitWebCredential = async () => new Promise((r) => { resolveSaved = r; });

  const offer = await f.broker.offerWebCredential(f.sender, {
    kind: 'changePassword',
    username: 'alice@fixture.test',
    password: 'synthetic-new-password',
    currentPassword: 'synthetic-old-password',
  });
  assert.equal(offer.status, 'offer');
  assert.equal(offer.action, 'update');

  const lockedView = await f.broker.beginWebCredential(f.sender, offer.offerId);
  assert.equal(lockedView.status, 'locked');
  // Password wiped from RAM once Core holds the locked capture.
  assert.equal(f.broker.webCredentialBroker.offers.get(7).password, '');
  assert.equal(f.broker.webCredentialBroker.offers.get(7).currentPassword, '');

  const pendingView = await f.broker.unlockWebCredential(f.sender, offer.offerId);
  assert.equal(pendingView.status, 'pending');

  // Preserve invalidation keeps active request alive for final saved reply.
  f.broker.invalidate(req);
  assert.equal(f.broker.webCredentialBroker.offers.size, 1);

  resolveSaved({ type: 'webCredentialSaved', requestId: req, mode: 'updated' });
  await flush();
  assert.equal(f.broker.webCredentialBroker.offers.size, 0);
  assert.deepEqual(f.prompts.at(-1).view, {
    status: 'saved',
    offerId: offer.offerId,
    mode: 'updated',
  });
});

test('WebCredentialBroker preserves offer across same-origin redirect via queryOffer and clears on cross-origin or TTL', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout', 'Date'] });
  const f = brokerFixture();
  const offer = await f.broker.offerWebCredential(f.sender, {
    kind: 'changePassword',
    username: 'alice@fixture.test',
    password: 'synthetic-new-password',
    currentPassword: 'synthetic-old-password',
  });
  assert.equal(offer.status, 'offer');

  // Same-origin redirect (/settings/password -> /settings) preserves RAM offer.
  f.broker.navigate(7, 0, 'https://fixture.test/settings');
  f.top.documentId = 'doc-settings';
  f.top.url = 'https://fixture.test/settings';
  const redirectedSender = {
    ...f.sender,
    documentId: 'doc-settings',
    url: 'https://fixture.test/settings',
  };
  const queried = await f.broker.queryWebCredentialOffer(redirectedSender);
  assert.equal(queried.status, 'offer');
  assert.equal(queried.offerId, offer.offerId);

  // Same-site HTTPS redirect (accounts.fixture.test -> myaccount.fixture.test) preserves offer
  // while keeping saved pageUrl/context locked to the original submission origin.
  f.broker.navigate(7, 0, 'https://myaccount.fixture.test/security');
  f.top.documentId = 'doc-myaccount';
  f.top.url = 'https://myaccount.fixture.test/security';
  const sameSiteSender = {
    ...f.sender,
    documentId: 'doc-myaccount',
    origin: 'https://myaccount.fixture.test',
    url: 'https://myaccount.fixture.test/security',
  };
  const sameSiteQueried = await f.broker.queryWebCredentialOffer(sameSiteSender);
  assert.equal(sameSiteQueried.status, 'offer');
  assert.equal(sameSiteQueried.offerId, offer.offerId);
  assert.equal(sameSiteQueried.origin, 'https://fixture.test');
  assert.equal(f.broker.webCredentialBroker.offers.get(7).pageUrl, 'https://fixture.test/settings/password');

  // HTTPS -> HTTP downgrade to same site immediately clears RAM offer.
  f.broker.navigate(7, 0, 'http://myaccount.fixture.test/security');
  assert.equal(f.broker.webCredentialBroker.offers.size, 0);

  // Cross-site navigation immediately clears RAM offer.
  f.top.documentId = 'doc-settings';
  f.top.url = 'https://fixture.test/settings/password';
  const offerCross = await f.broker.offerWebCredential(redirectedSender, {
    kind: 'login',
    username: 'cross@fixture.test',
    password: 'synthetic-cross-password',
    currentPassword: '',
  });
  assert.equal(offerCross.status, 'offer');
  f.broker.navigate(7, 0, 'https://other-site.test/home');
  assert.equal(f.broker.webCredentialBroker.offers.size, 0);
  assert.deepEqual(await f.broker.queryWebCredentialOffer(redirectedSender), { status: 'none' });

  // Shared public suffix (a.github.io -> b.github.io) is cross-site and clears RAM offer.
  f.top.documentId = 'doc-gh-a';
  f.top.url = 'https://a.github.io/login';
  const ghSender = {
    ...f.sender,
    documentId: 'doc-gh-a',
    origin: 'https://a.github.io',
    url: 'https://a.github.io/login',
  };
  const offerGh = await f.broker.offerWebCredential(ghSender, {
    kind: 'login',
    username: 'gh@example.test',
    password: 'synthetic-gh-password',
    currentPassword: '',
  });
  assert.equal(offerGh.status, 'offer');
  f.broker.navigate(7, 0, 'https://b.github.io/home');
  assert.equal(f.broker.webCredentialBroker.offers.size, 0);

  // TTL expiry after 60s clears offer and notifies tab.
  f.top.documentId = 'doc-settings';
  f.top.url = 'https://fixture.test/settings/password';
  const offer2 = await f.broker.offerWebCredential(redirectedSender, {
    kind: 'signup',
    username: 'bob@fixture.test',
    password: 'synthetic-signup-password',
    currentPassword: '',
  });
  assert.equal(offer2.status, 'offer');
  t.mock.timers.tick(60_000);
  assert.equal(f.broker.webCredentialBroker.offers.size, 0);
  assert.equal(f.prompts.at(-1).view.status, 'dismissed');
});

test('WebCredentialBroker cancel sends webCredentialCancel for active request and clears RAM', async () => {
  const f = brokerFixture();
  const offer = await f.broker.offerWebCredential(f.sender, {
    kind: 'changePassword',
    username: 'alice@fixture.test',
    password: 'synthetic-new-password',
    currentPassword: '',
  });
  await f.broker.beginWebCredential(f.sender, offer.offerId);
  const cancelledView = f.broker.cancelWebCredential(f.sender, offer.offerId);
  assert.equal(cancelledView.status, 'dismissed');
  assert.equal(f.broker.webCredentialBroker.offers.size, 0);
  assert.equal(f.calls.some((c) => c.op === 'cancel'), true);
});

test('router routes classifyCaptureForm, webCredential, and webCredentialReady for tab senders only', async () => {
  const f = brokerFixture();
  const router = createRouter(f.browser, f.broker, f.channel, async () => ({}));
  const popupSender = { id: 'extension', url: 'chrome-extension://extension/popup.html' };

  const captureGroup = {
    context: { path: '/settings/password', controlLabels: ['Update password'], ownerMeta: [] },
    fields: [
      { type: 'password', autocomplete: 'current-password', hints: 'old', inputMode: '', pattern: '', maxLength: -1 },
      { type: 'password', autocomplete: 'new-password', hints: 'new', inputMode: '', pattern: '', maxLength: -1 },
      { type: 'password', autocomplete: 'new-password', hints: 'confirm', inputMode: '', pattern: '', maxLength: -1 },
    ],
  };
  assert.deepEqual(await router.message({ action: 'classifyCaptureForm', group: captureGroup }, popupSender), {
    status: 'cancelled',
  });
  assert.deepEqual(await router.message({ action: 'classifyCaptureForm', group: captureGroup }, f.sender), {
    kind: 'changePassword',
    username: null,
    currentPassword: 0,
    newPassword: 1,
    confirmPassword: 2,
  });

  const offered = await router.message(
    {
      action: 'webCredential',
      op: 'offer',
      kind: 'changePassword',
      username: 'alice@fixture.test',
      password: 'synthetic-new-password',
      currentPassword: 'synthetic-old-password',
    },
    f.sender,
  );
  assert.equal(offered.status, 'offer');

  const ready = await router.message({ action: 'webCredentialReady' }, f.sender);
  assert.equal(ready.status, 'offer');
  assert.equal(ready.offerId, offered.offerId);
  f.broker.dismissWebCredential(f.sender, offered.offerId);
});

test('U4 separated login flow stages username across CAPTCHA, falls back to hidden username, ignores non-submit actions, and survives immediate navigation', async () => {
  const f = brokerFixture();
  const router = createRouter(f.browser, f.broker, f.channel, async () => ({}));
  const checked = [];
  f.channel.webCredentialCheck = async (payload) => {
    checked.push(payload);
    return {
      type: 'webCredentialOffer',
      requestId: payload.requestId,
      action: 'save',
      prefillTitle: 'accounts.google.test',
      entries: [],
    };
  };

  f.top.documentId = 'doc-u4-1';
  f.top.url = 'https://accounts.google.test/v3/signin/identifier';
  const senderFor = (url, docId) => ({
    id: 'extension',
    tab: { id: 7 },
    frameId: 0,
    documentId: docId,
    origin: new URL(url).origin,
    url,
  });

  // Non-submit action labels are ignored.
  assert.deepEqual(
    await router.message(
      {
        action: 'webCredential',
        op: 'stageUsername',
        actionLabel: 'Forgot email?',
        group: {
          context: { path: '/v3/signin/identifier', controlLabels: ['Next'], ownerMeta: [] },
          fields: [{ type: 'email', autocomplete: 'username', hints: 'Email', inputMode: '', pattern: '', maxLength: -1 }],
        },
        values: ['wrong@localhost'],
      },
      senderFor(f.top.url, f.top.documentId),
    ),
    { status: 'noop' },
  );

  // Step 1: stage username.
  assert.deepEqual(
    await router.message(
      {
        action: 'webCredential',
        op: 'stageUsername',
        actionLabel: 'Next / 下一步',
        group: {
          context: { path: '/v3/signin/identifier', controlLabels: ['Sign in', 'Next'], ownerMeta: [] },
          fields: [{ type: 'email', autocomplete: 'username', hints: 'Email', inputMode: '', pattern: '', maxLength: -1 }],
        },
        values: ['step.901@localhost'],
      },
      senderFor(f.top.url, f.top.documentId),
    ),
    { status: 'staged' },
  );

  // Step 2: CAPTCHA does not overwrite staged username.
  f.top.documentId = 'doc-u4-2';
  f.top.url = 'https://accounts.google.test/v3/signin/challenge/captcha';
  assert.deepEqual(
    await router.message(
      {
        action: 'webCredential',
        op: 'stageUsername',
        actionLabel: 'Continue',
        group: {
          context: { path: '/v3/signin/challenge/captcha', controlLabels: ['Verify you are human', 'Continue'], ownerMeta: [] },
          fields: [{ type: 'text', autocomplete: 'off', hints: 'captcha_code', inputMode: '', pattern: '', maxLength: -1 }],
        },
        values: ['KVA7'],
      },
      senderFor(f.top.url, f.top.documentId),
    ),
    { status: 'noop' },
  );

  // Step 3 (without hidden username) submitted right as top frame navigates same-site to myaccount.google.test.
  const step3Sender = senderFor('https://accounts.google.test/v3/signin/challenge/pwd', 'doc-u4-3');
  f.top.documentId = 'doc-u4-done';
  f.top.url = 'https://myaccount.google.test/';

  const captured = await router.message(
    {
      action: 'webCredential',
      op: 'capture',
      actionLabel: 'Next / 下一步',
      group: {
        context: { path: '/v3/signin/challenge/pwd', controlLabels: ['Welcome', 'Next'], ownerMeta: [] },
        fields: [{ type: 'password', autocomplete: 'current-password', hints: 'Passwd', inputMode: '', pattern: '', maxLength: -1 }],
      },
      values: ['StepDemo!901'],
    },
    step3Sender,
  );
  assert.equal(captured.status, 'offer');
  assert.equal(captured.username, 'step.901@localhost');
  assert.equal(checked.length, 1);
  assert.equal(checked[0].username, 'step.901@localhost');
  assert.equal(checked[0].pageUrl, 'https://accounts.google.test/v3/signin/challenge/pwd');
  assert.equal(checked[0].context.frameOrigin, 'https://accounts.google.test');

  // Querying from destination same-site origin still surfaces the offer.
  const queried = await router.message(
    { action: 'webCredential', op: 'queryOffer' },
    senderFor('https://myaccount.google.test/', 'doc-u4-done'),
  );
  assert.equal(queried.status, 'offer');
  assert.equal(queried.username, 'step.901@localhost');
  f.broker.dismissWebCredential(step3Sender, captured.offerId);

  // Hidden username takes precedence when present even if staged username is cleared.
  f.broker.invalidate();
  f.top.documentId = 'doc-u4-hidden';
  f.top.url = 'https://accounts.google.test/v3/signin/challenge/pwd';
  const hiddenCaptured = await router.message(
    {
      action: 'webCredential',
      op: 'capture',
      actionLabel: 'Next',
      group: {
        context: { path: '/v3/signin/challenge/pwd', controlLabels: ['Welcome', 'Next'], ownerMeta: [] },
        fields: [{ type: 'password', autocomplete: 'current-password', hints: 'Passwd', inputMode: '', pattern: '', maxLength: -1 }],
      },
      values: ['StepDemo!902'],
      hiddenFields: [{ type: 'email', autocomplete: 'username', hints: 'Username', inputMode: '', pattern: '', maxLength: -1 }],
      hiddenValues: ['hidden.902@localhost'],
    },
    senderFor(f.top.url, f.top.documentId),
  );
  assert.equal(hiddenCaptured.status, 'offer');
  assert.equal(hiddenCaptured.username, 'hidden.902@localhost');
  assert.equal(checked.at(-1).username, 'hidden.902@localhost');
  f.broker.dismissWebCredential(senderFor(f.top.url, f.top.documentId), hiddenCaptured.offerId);

  // Non-submit action label on capture is ignored.
  const ignored = await router.message(
    {
      action: 'webCredential',
      op: 'capture',
      actionLabel: 'Show password',
      group: {
        context: { path: '/v3/signin/challenge/pwd', controlLabels: ['Welcome'], ownerMeta: [] },
        fields: [{ type: 'password', autocomplete: 'current-password', hints: 'Passwd', inputMode: '', pattern: '', maxLength: -1 }],
      },
      values: ['StepDemo!903'],
    },
    senderFor(f.top.url, f.top.documentId),
  );
  assert.deepEqual(ignored, { status: 'noop' });
  assert.equal(checked.length, 2);
});
