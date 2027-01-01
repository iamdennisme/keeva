import {
  ensureProtocolConfig,
  isValidPageUrl,
  protocolConfig,
  resolveWebCredentialError,
} from './protocol.mjs';
import {
  cancelled,
  framePath,
  frameTargetOptions,
  isFirefoxRuntime,
  isFrameActive,
  origin,
  syntheticDocumentId,
} from './broker_context.mjs';
import {
  inspectWebCaptureForm as wasmInspectWebCaptureForm,
  inspectWebForms as wasmInspectWebForms,
  isNonSubmitAction as wasmIsNonSubmitAction,
  pickHiddenCaptureUsername as wasmPickHiddenCaptureUsername,
  registrableDomain as wasmRegistrableDomain,
  registrableDomainSync as wasmRegistrableDomainSync,
} from './crypto/noise.mjs';

const VALID_KINDS = new Set(['login', 'signup', 'changePassword']);
const MAX_USERNAME_BYTES = 2048;
const MAX_PASSWORD_BYTES = 4096;
const MAX_CAPTURE_FIELDS = 128;
const STAGED_USERNAME_TTL_MS = 5 * 60 * 1000;
const utf8 = new TextEncoder();

function hasControlChar(value) {
  for (let i = 0; i < value.length; i++) {
    const ch = value.charCodeAt(i);
    if (ch <= 0x1f || (ch >= 0x7f && ch <= 0x9f)) return true;
  }
  return false;
}

function validUtf8Bytes(value, maxBytes, allowEmpty) {
  if (typeof value !== 'string' || (!allowEmpty && value.length === 0)) return false;
  const encoded = utf8.encode(value);
  try {
    return (allowEmpty || encoded.length > 0) && encoded.length <= maxBytes;
  } finally {
    encoded.fill(0);
  }
}

export class WebCredentialBroker {
  constructor(
    browser,
    channel,
    {
      resolveContext,
      makeRequestId,
      inspectWebForms = wasmInspectWebForms,
      inspectWebCaptureForm = wasmInspectWebCaptureForm,
      pickHiddenCaptureUsername = wasmPickHiddenCaptureUsername,
      isNonSubmitAction = wasmIsNonSubmitAction,
      registrableDomain = wasmRegistrableDomain,
      registrableDomainSync = wasmRegistrableDomainSync,
    } = {},
  ) {
    this.browser = browser;
    this.channel = channel;
    this.resolveContext = resolveContext;
    this.makeRequestId = makeRequestId;
    this.inspectWebForms = inspectWebForms;
    this.inspectWebCaptureForm = inspectWebCaptureForm;
    this.pickHiddenCaptureUsername = pickHiddenCaptureUsername;
    this.isNonSubmitAction = isNonSubmitAction;
    this.registrableDomain = registrableDomain;
    this.registrableDomainSync = registrableDomainSync;
    this.offers = new Map();
    this.stagedUsernames = new Map();
  }

  #resolveHttpsSiteSync(originStr) {
    if (!originStr) return null;
    try {
      const parsed = new URL(originStr);
      if (parsed.protocol !== 'https:' || parsed.port !== '') return null;
      return this.registrableDomainSync(parsed.hostname) || null;
    } catch {
      return null;
    }
  }

  async #resolveHttpsSite(originStr) {
    if (!originStr) return null;
    try {
      const parsed = new URL(originStr);
      if (parsed.protocol !== 'https:' || parsed.port !== '') return null;
      return (await this.registrableDomain(parsed.hostname)) || null;
    } catch {
      return null;
    }
  }

  #isOriginCompatibleSync(candidateOrigin, baseOrigin, baseSite) {
    if (!candidateOrigin || !baseOrigin) return false;
    if (candidateOrigin === baseOrigin) return true;
    if (!baseSite) return false;
    const candSite = this.#resolveHttpsSiteSync(candidateOrigin);
    return Boolean(candSite && candSite === baseSite);
  }

  #clearStagedUsername(tabId) {
    const staged = this.stagedUsernames.get(tabId);
    if (!staged) return;
    this.stagedUsernames.delete(tabId);
    clearTimeout(staged.timer);
    staged.timer = undefined;
    staged.username = '';
  }

  #getStagedUsername(tabId, frameOrigin) {
    const staged = this.stagedUsernames.get(tabId);
    if (!staged) return null;
    if (Date.now() >= staged.expires) {
      this.#clearStagedUsername(tabId);
      return null;
    }
    if (!this.#isOriginCompatibleSync(frameOrigin, staged.frameOrigin, staged.frameSite)) {
      return null;
    }
    return staged.username;
  }

  #push(tabId, view) {
    if (!Number.isInteger(tabId) || tabId < 0) return;
    void this.browser.tabs
      ?.sendMessage?.(tabId, { action: 'webCredentialPrompt', view }, { frameId: 0 })
      ?.catch?.(() => {});
  }

  #clearOffer(tabId, cancelNative = true) {
    const offer = this.offers.get(tabId);
    if (!offer) return null;
    this.offers.delete(tabId);
    clearTimeout(offer.timer);
    offer.timer = undefined;
    offer.password = '';
    offer.currentPassword = '';
    if (cancelNative && offer.activeRequestId) {
      const id = offer.activeRequestId;
      offer.activeRequestId = undefined;
      try {
        this.channel.webCredentialCancel?.(id)?.catch?.(() => {});
      } catch {
        /* Transport ended. */
      }
    }
    return offer;
  }

  async #resolveBound(sender) {
    const context = await this.resolveContext(sender).catch(() => null);
    if (!context) return null;
    const firefox = isFirefoxRuntime(this.browser);
    const frame = await this.browser.webNavigation
      .getFrame({ tabId: context.tabId, frameId: context.frameId })
      .catch(() => null);
    const pageUrl = frame?.url;
    if (!isValidPageUrl(pageUrl) || origin(pageUrl) !== context.frameOrigin) return null;
    const proof = await this.browser.tabs
      .sendMessage(
        context.tabId,
        { action: 'document', op: 'attest' },
        frameTargetOptions(this.browser, context),
      )
      .catch(() => null);
    const proofOrigin = proof?.origin ?? (firefox ? origin(proof?.url) : undefined);
    const proofDocId =
      proof?.documentId ||
      (firefox && proofOrigin
        ? syntheticDocumentId(context.tabId, context.frameId, proofOrigin)
        : '');
    if (
      !proof ||
      typeof proofOrigin !== 'string' ||
      proofOrigin === 'null' ||
      proofOrigin !== context.frameOrigin ||
      proofDocId !== context.documentId ||
      (proof.frameId !== undefined && proof.frameId !== context.frameId)
    ) {
      return null;
    }
    return { context, pageUrl };
  }

  async #resolveCaptureBound(sender) {
    const strict = await this.#resolveBound(sender);
    if (strict) return strict;
    const tabId = sender?.tab?.id;
    const firefox = isFirefoxRuntime(this.browser);
    if (
      sender?.id !== this.browser.runtime.id ||
      !Number.isInteger(tabId) ||
      sender.frameId !== 0 ||
      !isValidPageUrl(sender.url)
    ) {
      return null;
    }
    const senderUrlOrigin = origin(sender.url);
    const senderOrigin = sender.origin ?? (firefox ? senderUrlOrigin : undefined);
    const docId =
      sender.documentId ||
      (firefox && senderOrigin ? syntheticDocumentId(tabId, 0, senderOrigin) : '');
    if (!senderOrigin || senderOrigin === 'null' || senderOrigin !== senderUrlOrigin || !docId) {
      return null;
    }
    const [tab, top] = await Promise.all([
      this.browser.tabs.get(tabId).catch(() => null),
      this.browser.webNavigation.getFrame({ tabId, frameId: 0 }).catch(() => null),
    ]);
    if (!tab?.active || !top || !isFrameActive(this.browser, top)) {
      return null;
    }
    const topOrigin = origin(top.url);
    const baseSite = await this.#resolveHttpsSite(senderOrigin);
    if (!this.#isOriginCompatibleSync(topOrigin, senderOrigin, baseSite)) {
      return null;
    }
    const path = framePath(sender.url);
    return {
      context: {
        tabId,
        frameId: 0,
        topDocumentId: docId,
        documentId: docId,
        frameOrigin: senderOrigin,
        topOrigin: senderOrigin,
        ...(path ? { framePath: path } : {}),
      },
      pageUrl: sender.url,
    };
  }

  async #verifyTabSender(sender, offerId, requireOfferId = true) {
    const tabId = sender?.tab?.id;
    const firefox = isFirefoxRuntime(this.browser);
    if (
      sender?.id !== this.browser.runtime.id ||
      !Number.isInteger(tabId) ||
      sender.frameId !== 0
    ) {
      return null;
    }
    const offer = this.offers.get(tabId);
    if (!offer) return null;
    if (requireOfferId && offer.offerId !== offerId) return null;
    if (offer.view.status === 'offer' && Date.now() >= offer.expires) {
      this.#clearOffer(tabId, false);
      return null;
    }
    const senderUrlOrigin = origin(sender.url);
    const senderOrigin = sender.origin ?? (firefox ? senderUrlOrigin : undefined);
    if (
      !senderOrigin ||
      senderOrigin !== senderUrlOrigin ||
      !this.#isOriginCompatibleSync(senderOrigin, offer.context.topOrigin, offer.topSite)
    ) {
      return null;
    }
    const top = await this.browser.webNavigation
      .getFrame({ tabId, frameId: 0 })
      .catch(() => null);
    if (
      !top ||
      !isFrameActive(this.browser, top) ||
      !this.#isOriginCompatibleSync(origin(top.url), offer.context.topOrigin, offer.topSite)
    ) {
      return null;
    }
    return offer;
  }

  async stageUsername(sender, msg) {
    if (
      !msg?.group ||
      typeof msg.group !== 'object' ||
      !Array.isArray(msg.values) ||
      msg.values.length > MAX_CAPTURE_FIELDS
    ) {
      return { status: 'noop' };
    }
    const bound = await this.#resolveCaptureBound(sender);
    if (!bound) return { status: 'noop' };
    if (
      typeof msg.actionLabel === 'string' &&
      msg.actionLabel.trim() &&
      (await this.isNonSubmitAction(msg.actionLabel).catch(() => false))
    ) {
      return { status: 'noop' };
    }
    let inspected;
    try {
      inspected = await this.inspectWebForms({ groups: [msg.group], fallbackField: null });
    } catch {
      return { status: 'noop' };
    }
    const first = inspected?.groups?.[0];
    if (
      !first ||
      !Number.isInteger(first.username) ||
      first.password !== null ||
      first.totp !== null
    ) {
      return { status: 'noop' };
    }
    const username = String(msg.values[first.username] || '').trim();
    if (hasControlChar(username) || !validUtf8Bytes(username, MAX_USERNAME_BYTES, false)) {
      return { status: 'noop' };
    }
    const { context } = bound;
    const [topSite, frameSite] = await Promise.all([
      this.#resolveHttpsSite(context.topOrigin),
      this.#resolveHttpsSite(context.frameOrigin),
    ]);
    this.#clearStagedUsername(context.tabId);
    const entry = {
      username,
      frameOrigin: context.frameOrigin,
      topOrigin: context.topOrigin,
      frameSite,
      topSite,
      expires: Date.now() + STAGED_USERNAME_TTL_MS,
      timer: undefined,
    };
    entry.timer = setTimeout(() => {
      if (this.stagedUsernames.get(context.tabId) === entry) {
        this.#clearStagedUsername(context.tabId);
      }
    }, STAGED_USERNAME_TTL_MS);
    entry.timer.unref?.();
    this.stagedUsernames.set(context.tabId, entry);
    return { status: 'staged' };
  }

  async capture(sender, msg) {
    if (
      !msg?.group ||
      typeof msg.group !== 'object' ||
      !Array.isArray(msg.values) ||
      msg.values.length > MAX_CAPTURE_FIELDS
    ) {
      return cancelled();
    }
    const bound = await this.#resolveCaptureBound(sender);
    if (!bound) return cancelled();
    if (
      typeof msg.actionLabel === 'string' &&
      msg.actionLabel.trim() &&
      (await this.isNonSubmitAction(msg.actionLabel).catch(() => false))
    ) {
      return { status: 'noop' };
    }
    let inspection;
    try {
      inspection = await this.inspectWebCaptureForm(msg.group);
    } catch {
      return { status: 'noop' };
    }
    if (!inspection || !VALID_KINDS.has(inspection.kind) || !Number.isInteger(inspection.newPassword)) {
      return { status: 'noop' };
    }
    const password = String(msg.values[inspection.newPassword] || '');
    if (!password) return { status: 'noop' };
    if (Number.isInteger(inspection.confirmPassword)) {
      const confirm = String(msg.values[inspection.confirmPassword] || '');
      if (confirm !== password) return { status: 'noop' };
    }
    let username = Number.isInteger(inspection.username)
      ? String(msg.values[inspection.username] || '').trim()
      : '';
    if (
      !username &&
      Array.isArray(msg.hiddenFields) &&
      msg.hiddenFields.length > 0 &&
      msg.hiddenFields.length <= MAX_CAPTURE_FIELDS &&
      Array.isArray(msg.hiddenValues)
    ) {
      try {
        const hiddenIdx = await this.pickHiddenCaptureUsername(msg.hiddenFields);
        if (Number.isInteger(hiddenIdx)) {
          username = String(msg.hiddenValues[hiddenIdx] || '').trim();
        }
      } catch { /* ignore */ }
    }
    if (!username && (inspection.kind === 'login' || inspection.kind === 'signup')) {
      username = this.#getStagedUsername(bound.context.tabId, bound.context.frameOrigin) || '';
    }
    const currentPassword = Number.isInteger(inspection.currentPassword)
      ? String(msg.values[inspection.currentPassword] || '')
      : '';
    return this.#offerBound(bound.context, bound.pageUrl, {
      kind: inspection.kind,
      username,
      password,
      currentPassword,
    });
  }

  async offer(sender, msg) {
    const kind = msg?.kind;
    const username = typeof msg?.username === 'string' ? msg.username : '';
    const password = msg?.password;
    const currentPassword = typeof msg?.currentPassword === 'string' ? msg.currentPassword : '';
    if (
      !VALID_KINDS.has(kind) ||
      hasControlChar(username) ||
      !validUtf8Bytes(username, MAX_USERNAME_BYTES, true) ||
      !validUtf8Bytes(password, MAX_PASSWORD_BYTES, false) ||
      !validUtf8Bytes(currentPassword, MAX_PASSWORD_BYTES, true)
    ) {
      return cancelled();
    }
    const bound = await this.#resolveBound(sender);
    if (!bound) return cancelled();
    return this.#offerBound(bound.context, bound.pageUrl, {
      kind,
      username,
      password,
      currentPassword,
    });
  }

  async #offerBound(context, pageUrl, { kind, username, password, currentPassword }) {
    const { REQUEST_LIFETIME_MS } = await ensureProtocolConfig();
    if (
      !VALID_KINDS.has(kind) ||
      hasControlChar(username) ||
      !validUtf8Bytes(username, MAX_USERNAME_BYTES, true) ||
      !validUtf8Bytes(password, MAX_PASSWORD_BYTES, false) ||
      !validUtf8Bytes(currentPassword, MAX_PASSWORD_BYTES, true)
    ) {
      return cancelled();
    }
    const state =
      this.channel.state?.status === 'ready'
        ? this.channel.state
        : await this.channel.connect({ pair: false }).catch(() => ({ status: 'offline' }));
    if (state.status !== 'ready') {
      return { status: 'offline' };
    }
    const [topSite, frameSite] = await Promise.all([
      this.#resolveHttpsSite(context.topOrigin),
      this.#resolveHttpsSite(context.frameOrigin),
    ]);
    let reply;
    try {
      reply = await this.channel.webCredentialCheck({
        requestId: this.makeRequestId(),
        context,
        pageUrl,
        kind,
        username,
        password,
        ...(currentPassword ? { currentPassword } : {}),
      });
    } catch {
      return { status: 'noop' };
    }
    if (!reply) return { status: 'noop' };
    let action;
    let suggestedTitle = '';
    let suggestedEntryToken = '';
    let prefillTitle = '';
    let entries = [];
    let isLocked = false;
    if (reply.type === 'webCredentialOffer') {
      if (reply.action === 'noop') {
        const prev = this.offers.get(context.tabId);
        if (prev?.view.status === 'offer') this.#clearOffer(context.tabId, false);
        return { status: 'noop' };
      }
      if (reply.action !== 'update' && reply.action !== 'save') {
        return { status: 'noop' };
      }
      action = reply.action;
      suggestedTitle = typeof reply.suggestedTitle === 'string' ? reply.suggestedTitle : '';
      suggestedEntryToken =
        typeof reply.suggestedEntryToken === 'string' ? reply.suggestedEntryToken : '';
      prefillTitle = typeof reply.prefillTitle === 'string' ? reply.prefillTitle : '';
      entries = Array.isArray(reply.entries) ? reply.entries : [];
    } else if (reply.type === 'locked') {
      action = kind === 'changePassword' ? 'update' : 'save';
      isLocked = true;
    } else {
      return { status: 'noop' };
    }

    if (!prefillTitle) {
      try {
        prefillTitle = new URL(pageUrl).hostname || '';
      } catch {
        prefillTitle = '';
      }
    }

    this.#clearOffer(context.tabId, true);
    const offerId = this.makeRequestId();
    const view = {
      status: 'offer',
      offerId,
      action,
      kind,
      suggestedTitle,
      suggestedEntryToken,
      prefillTitle,
      entries,
      username,
      passwordLength: [...password].length,
      origin: context.frameOrigin,
      vaultLocked: isLocked,
    };
    const entry = {
      tabId: context.tabId,
      offerId,
      context,
      pageUrl,
      topSite,
      frameSite,
      kind,
      username,
      password,
      currentPassword,
      view,
      expires: Date.now() + REQUEST_LIFETIME_MS,
      busy: false,
      activeRequestId: undefined,
      timer: undefined,
    };
    entry.timer = setTimeout(() => {
      if (this.offers.get(context.tabId) === entry && entry.view.status === 'offer') {
        this.#clearOffer(context.tabId, false);
        this.#push(context.tabId, { status: 'dismissed', offerId });
      }
    }, REQUEST_LIFETIME_MS);
    entry.timer.unref?.();
    this.offers.set(context.tabId, entry);
    this.#push(context.tabId, view);
    return { ...view };
  }

  async queryOffer(sender, { push = false } = {}) {
    const offer = await this.#verifyTabSender(sender, undefined, false);
    if (!offer) return { status: 'none' };
    const view = { ...offer.view };
    if (push) this.#push(offer.tabId, view);
    return view;
  }

  async begin(sender, offerId) {
    await ensureProtocolConfig();
    if (typeof offerId !== 'string' || !offerId) return cancelled();
    const offer = await this.#verifyTabSender(sender, offerId, true);
    if (!offer || offer.view.status !== 'offer' || offer.busy) return cancelled();
    offer.busy = true;
    try {
      const state =
        this.channel.state?.status === 'ready'
          ? this.channel.state
          : await this.channel.connect({ pair: false }).catch(() => ({ status: 'offline' }));
      if (this.offers.get(offer.tabId) !== offer) return cancelled();
      if (state.status !== 'ready') {
        return this.#failOffer(offer, 'unavailable');
      }
      const reqId = this.makeRequestId();
      offer.activeRequestId = reqId;
      const reply = await this.channel.webCredentialBegin({
        requestId: reqId,
        context: offer.context,
        pageUrl: offer.pageUrl,
        kind: offer.kind,
        username: offer.username,
        password: offer.password,
        ...(offer.currentPassword ? { currentPassword: offer.currentPassword } : {}),
      });
      if (this.offers.get(offer.tabId) !== offer || offer.activeRequestId !== reqId) {
        return cancelled();
      }
      if (reply.requestId !== reqId) {
        return this.#failOffer(offer, 'unavailable');
      }
      return this.#handleBeginOrUnlockReply(offer, reqId, reply);
    } catch {
      return this.offers.get(offer.tabId) === offer
        ? this.#failOffer(offer, 'unavailable')
        : cancelled();
    } finally {
      offer.busy = false;
    }
  }

  async commit(sender, msg) {
    await ensureProtocolConfig();
    const offerId = msg?.offerId;
    if (typeof offerId !== 'string' || !offerId) return cancelled();
    const offer = await this.#verifyTabSender(sender, offerId, true);
    if (!offer || offer.view.status !== 'offer' || offer.busy) return cancelled();
    const targetMode =
      msg.targetMode === 'existing' || msg.targetMode === 'newLogin' ? msg.targetMode : undefined;
    const entryToken =
      typeof msg.entryToken === 'string' && msg.entryToken ? msg.entryToken : undefined;
    const title = typeof msg.title === 'string' ? msg.title.trim() : undefined;
    const username =
      typeof msg.username === 'string' && !hasControlChar(msg.username)
        ? msg.username.trim()
        : offer.username;
    if (
      (title !== undefined && (hasControlChar(title) || !validUtf8Bytes(title, 1024, true))) ||
      !validUtf8Bytes(username, MAX_USERNAME_BYTES, true)
    ) {
      return this.#failOffer(offer, 'invalidCredential');
    }
    offer.busy = true;
    try {
      const state =
        this.channel.state?.status === 'ready'
          ? this.channel.state
          : await this.channel.connect({ pair: false }).catch(() => ({ status: 'offline' }));
      if (this.offers.get(offer.tabId) !== offer) return cancelled();
      if (state.status !== 'ready') {
        return this.#failOffer(offer, 'unavailable');
      }
      const reqId = this.makeRequestId();
      offer.activeRequestId = reqId;
      offer.view = { ...offer.view, username, ...(title ? { prefillTitle: title } : {}) };
      const reply = await this.channel.webCredentialCommit({
        requestId: reqId,
        context: offer.context,
        pageUrl: offer.pageUrl,
        kind: offer.kind,
        username,
        password: offer.password,
        ...(offer.currentPassword ? { currentPassword: offer.currentPassword } : {}),
        ...(targetMode ? { targetMode } : {}),
        ...(entryToken ? { entryToken } : {}),
        ...(title !== undefined ? { title } : {}),
      });
      if (this.offers.get(offer.tabId) !== offer || offer.activeRequestId !== reqId) {
        return cancelled();
      }
      if (reply.requestId !== reqId) {
        return this.#failOffer(offer, 'unavailable');
      }
      return this.#handleBeginOrUnlockReply(offer, reqId, reply);
    } catch {
      return this.offers.get(offer.tabId) === offer
        ? this.#failOffer(offer, 'unavailable')
        : cancelled();
    } finally {
      offer.busy = false;
    }
  }

  async unlock(sender, offerId, { openWindow = false } = {}) {
    await ensureProtocolConfig();
    if (typeof offerId !== 'string' || !offerId) return cancelled();
    const offer = await this.#verifyTabSender(sender, offerId, true);
    if (!offer || offer.view.status !== 'locked' || !offer.activeRequestId || offer.busy) {
      return cancelled();
    }
    offer.busy = true;
    const reqId = offer.activeRequestId;
    try {
      await this.channel.allowForeground?.();
      if (this.offers.get(offer.tabId) !== offer || offer.activeRequestId !== reqId) {
        return cancelled();
      }
      const reply = await this.channel.webCredentialUnlock({
        requestId: reqId,
        context: offer.context,
        ...(openWindow === true ? { openWindow: true } : {}),
      });
      if (this.offers.get(offer.tabId) !== offer || offer.activeRequestId !== reqId) {
        return cancelled();
      }
      if (reply.requestId !== reqId) {
        return this.#failOffer(offer, 'unavailable');
      }
      return this.#handleBeginOrUnlockReply(offer, reqId, reply);
    } catch {
      return this.offers.get(offer.tabId) === offer
        ? this.#failOffer(offer, 'unavailable')
        : cancelled();
    } finally {
      offer.busy = false;
    }
  }

  #handleBeginOrUnlockReply(offer, reqId, reply) {
    if (reply.type === 'locked') {
      clearTimeout(offer.timer);
      offer.timer = undefined;
      offer.password = '';
      offer.currentPassword = '';
      offer.view = { ...offer.view, status: 'locked' };
      this.#push(offer.tabId, offer.view);
      return { ...offer.view };
    }
    if (reply.type === 'webCredentialPending') {
      clearTimeout(offer.timer);
      offer.timer = undefined;
      offer.password = '';
      offer.currentPassword = '';
      offer.view = { ...offer.view, status: 'pending' };
      this.#push(offer.tabId, offer.view);
      void this.#awaitCompletion(offer, reqId);
      return { ...offer.view };
    }
    if (reply.type === 'webCredentialSaved') {
      const savedView = {
        status: 'saved',
        offerId: offer.offerId,
        mode: reply.mode,
        title: offer.view.suggestedTitle || offer.view.prefillTitle || '',
        username: offer.view.username || '',
        origin: offer.view.origin || '',
      };
      this.#clearStagedUsername(offer.tabId);
      this.#clearOffer(offer.tabId, false);
      this.#push(offer.tabId, savedView);
      return savedView;
    }
    if (reply.type === 'webCredentialNoop') {
      this.#clearOffer(offer.tabId, false);
      this.#push(offer.tabId, { status: 'dismissed', offerId: offer.offerId });
      return { status: 'noop' };
    }
    return this.#failOffer(offer, reply.code || 'unavailable');
  }

  async #awaitCompletion(offer, reqId) {
    try {
      const reply = await this.channel.awaitWebCredential(reqId);
      if (this.offers.get(offer.tabId) !== offer || offer.activeRequestId !== reqId) return;
      if (reply.requestId === reqId && reply.type === 'webCredentialSaved') {
        this.#clearStagedUsername(offer.tabId);
        this.#clearOffer(offer.tabId, false);
        this.#push(offer.tabId, {
          status: 'saved',
          offerId: offer.offerId,
          mode: reply.mode,
        });
        return;
      }
      this.#failOffer(offer, reply?.code || 'unavailable');
    } catch {
      if (this.offers.get(offer.tabId) === offer && offer.activeRequestId === reqId) {
        this.#failOffer(offer, 'unavailable');
      }
    }
  }

  #failOffer(offer, code) {
    this.#clearOffer(offer.tabId, false);
    const view = {
      status: 'error',
      offerId: offer.offerId,
      code,
      errorSpec: resolveWebCredentialError(code),
    };
    this.#push(offer.tabId, view);
    return view;
  }

  cancel(sender, offerId) {
    const tabId = sender?.tab?.id;
    if (sender?.id !== this.browser.runtime.id || !Number.isInteger(tabId)) {
      return { status: 'dismissed' };
    }
    const offer = this.offers.get(tabId);
    if (!offer || (offerId && offer.offerId !== offerId)) {
      return { status: 'dismissed' };
    }
    this.#clearOffer(tabId, true);
    const view = { status: 'dismissed', offerId: offer.offerId };
    this.#push(tabId, view);
    return view;
  }

  dismiss(sender, offerId) {
    return this.cancel(sender, offerId);
  }

  navigate(tabId, frameId, url) {
    const staged = this.stagedUsernames.get(tabId);
    if (staged) {
      if (!url) {
        this.#clearStagedUsername(tabId);
      } else if (!frameId) {
        const nextOrigin = origin(url);
        if (!this.#isOriginCompatibleSync(nextOrigin, staged.topOrigin, staged.topSite)) {
          this.#clearStagedUsername(tabId);
        }
      }
    }
    const offer = this.offers.get(tabId);
    if (!offer) return;
    if (!url) {
      this.#clearOffer(tabId, true);
      return;
    }
    if (!frameId) {
      const nextOrigin = origin(url);
      if (!this.#isOriginCompatibleSync(nextOrigin, offer.context.topOrigin, offer.topSite)) {
        this.#clearOffer(tabId, true);
        return;
      }
      if (offer.view.status === 'offer' && Date.now() >= offer.expires) {
        this.#clearOffer(tabId, false);
      }
      return;
    }
    if (frameId === offer.context.frameId && origin(url) !== offer.context.frameOrigin) {
      this.#clearOffer(tabId, true);
    }
  }

  invalidate(preserveRequestId) {
    if (!preserveRequestId) {
      for (const tabId of [...this.stagedUsernames.keys()]) {
        this.#clearStagedUsername(tabId);
      }
    }
    for (const [tabId, offer] of [...this.offers.entries()]) {
      if (preserveRequestId && offer.activeRequestId === preserveRequestId) continue;
      this.#clearOffer(tabId, true);
      this.#push(tabId, { status: 'dismissed', offerId: offer.offerId });
    }
  }
}
