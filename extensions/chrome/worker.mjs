import { NativeChannel } from './crypto/channel.mjs';
import { AutofillBroker } from './broker.mjs';
import { createRouter } from './router.mjs';
import './i18n.js';
import './ui_views.js';
import { ensureProtocolConfig, resolveWebTotpError } from './protocol.mjs';

function t(key, subs) {
  return globalThis.chrome?.i18n?.getMessage?.(key, subs) || key;
}

function enrichWebTotpView(view) {
  if (view?.status !== 'webTotpError' || view.errorSpec) return view;
  try {
    return { ...view, errorSpec: resolveWebTotpError(view.code) };
  } catch {
    return view;
  }
}

export function createWorkerHandlers(browser, broker, appearanceSettingsOverride) {
  const storageReady = browser.storage.local.setAccessLevel({ accessLevel: 'TRUSTED_CONTEXTS' });
  async function readAppearance() {
    await storageReady;
    return (await browser.storage.local.get('appearance')).appearance;
  }
  async function broadcast(message) {
    const tabs = await browser.tabs.query({});
    await Promise.allSettled(
      tabs
        .filter((tab) => Number.isInteger(tab?.id) && tab.id >= 0)
        .map((tab) => browser.tabs.sendMessage(tab.id, message)),
    );
  }
  function invalidate(preserveRequestId) {
    broker.invalidate(preserveRequestId);
    const message = preserveRequestId ? { action: 'invalidate', preserveRequestId } : { action: 'invalidate' };
    void broadcast(message).catch(() => {});
    const popupChanged = preserveRequestId
      ? { action: 'popupChanged', view: { status: 'cancelled' }, preserveRequestId }
      : { action: 'popupChanged', view: { status: 'cancelled' } };
    void browser.runtime.sendMessage(popupChanged).catch(() => {});
  }
  let appearanceWrite = Promise.resolve();
  function onEvent(event) {
    if (event.type === 'invalidate') invalidate(event.preserveRequestId);
    if (event.type === 'appearance') {
      appearanceWrite = appearanceWrite
        .then(async () => {
          const appearanceSettings = appearanceSettingsOverride ?? (await ensureProtocolConfig()).APPEARANCE_SETTINGS;
          if (!Object.entries(appearanceSettings).every(([key, allowed]) => allowed.includes(event[key]))) {
            return;
          }
          const appearance = Object.fromEntries(Object.keys(appearanceSettings).map((key) => [key, event[key]]));
          await storageReady;
          await browser.storage.local.set({ appearance });
          const msg = { action: 'appearanceChanged', appearance };
          await Promise.allSettled([browser.runtime.sendMessage(msg), broadcast(msg)]);
        })
        .catch(() => {});
    }
  }
  let shortcutScan;
  let inlineScan;
  const INLINE_TERMINAL = new Set([
    'appNotRunning', 'serviceDisabled', 'hostMissing',
    'webTotpSaved', 'webTotpError', 'cancelled', 'offline', 'unpaired', 'revoked', 'hostChanged',
  ]);
  const INLINE_ACTIONABLE = new Set([
    'appNotRunning', 'serviceDisabled', 'hostMissing',
    'webTotpSaved', 'webTotpError', 'webTotpLocked', 'offline', 'unpaired', 'revoked', 'hostChanged',
  ]);
  function sendInlineStatus(attempt, view) {
    if (!attempt || !Number.isInteger(attempt.tabId) || attempt.tabId < 0 || !attempt.documentId) return;
    void browser.tabs
      .sendMessage(attempt.tabId, { action: 'webTotpStatus', view }, { documentId: attempt.documentId })
      .catch(() => {});
  }
  function toast(tabId, view) {
    if (!Number.isInteger(tabId) || tabId < 0) return;
    const enriched = view?.status === 'webTotpError' && !view.errorSpec
      ? enrichWebTotpView(view)
      : view;
    const message = globalThis.KeevaUIViews?.resolveWebTotpToast(enriched);
    if (!message) return;
    void browser.tabs.sendMessage(tabId, { action: 'toast', ...message }, { frameId: 0 }).catch(() => {});
  }
  function finishShortcut(attempt, view) {
    if (shortcutScan !== attempt) return;
    shortcutScan = undefined;
    toast(attempt.tabId, view);
  }
  function finishInline(attempt, view, { allowToast = true } = {}) {
    if (inlineScan !== attempt) return;
    inlineScan = undefined;
    sendInlineStatus(attempt, view);
    if (allowToast && INLINE_ACTIONABLE.has(view?.status)) toast(attempt.tabId, view);
  }
  function onWebTotp(rawView) {
    const view = enrichWebTotpView(rawView);
    void browser.runtime.sendMessage({ action: 'webTotpChanged', view }).catch(() => {});
    const inline = inlineScan;
    if (inline) {
      inline.view = view;
      sendInlineStatus(inline, view);
      if (inline.phase !== 'starting') {
        if (INLINE_TERMINAL.has(view?.status)) {
          finishInline(inline, view, { allowToast: view.status !== 'cancelled' });
        } else if (view?.status === 'webTotpLocked' && inline.lastToastStatus !== 'webTotpLocked') {
          inline.lastToastStatus = 'webTotpLocked';
          toast(inline.tabId, view);
        } else if (view?.status === 'webTotpPending' || view?.status === 'webTotpUploading') {
          inline.lastToastStatus = undefined;
        }
      }
    }
    const attempt = shortcutScan;
    if (!attempt) return;
    attempt.view = view;
    if (attempt.phase === 'starting') return;
    if (view?.status === 'webTotpSaved' || view?.status === 'webTotpError') {
      finishShortcut(attempt, view);
    } else if (view?.status === 'cancelled') {
      queueMicrotask(() => {
        if (shortcutScan === attempt && attempt.view?.status === 'cancelled') shortcutScan = undefined;
      });
    }
  }
  async function webTotpElement(msg, sender, router) {
    if (msg.op !== 'begin') return router.message(msg, sender);
    const tabId = sender?.tab?.id;
    const documentId = sender?.documentId;
    const attempt = !inlineScan && Number.isInteger(tabId) && tabId >= 0 && documentId
      ? { tabId, documentId, contextKey: msg.contextKey, phase: 'starting' }
      : undefined;
    if (attempt) inlineScan = attempt;
    let view;
    try {
      view = enrichWebTotpView(await router.message(msg, sender));
    } catch (error) {
      if (inlineScan === attempt) inlineScan = undefined;
      throw error;
    }
    if (!attempt) {
      if (Number.isInteger(tabId) && tabId >= 0 && documentId) {
        void browser.tabs
          .sendMessage(tabId, { action: 'webTotpStatus', view }, { documentId })
          .catch(() => {});
      }
      if (INLINE_ACTIONABLE.has(view?.status)) toast(tabId, view);
      return view;
    }
    if (view?.status === 'webTotpPending' || view?.status === 'webTotpLocked') {
      attempt.phase = view.status === 'webTotpLocked' ? 'locked' : 'pending';
      if (INLINE_TERMINAL.has(attempt.view?.status)) {
        finishInline(attempt, attempt.view, { allowToast: attempt.view.status !== 'cancelled' });
      } else if (view.status === 'webTotpLocked' && attempt.lastToastStatus !== 'webTotpLocked') {
        attempt.lastToastStatus = 'webTotpLocked';
        sendInlineStatus(attempt, view);
        toast(attempt.tabId, view);
      }
    } else {
      finishInline(attempt, view, { allowToast: view?.status !== 'cancelled' });
    }
    return view;
  }
  async function scanTotp(tabId, router) {
    await ensureProtocolConfig();
    void browser.action?.openPopup?.()?.catch?.(() => {});
    const attempt = !shortcutScan && Number.isInteger(tabId) && tabId >= 0
      ? { tabId, phase: 'starting' } : undefined;
    if (attempt) shortcutScan = attempt;
    let view;
    try {
      view = enrichWebTotpView(await router.scanTotp(tabId));
    } catch (error) {
      if (shortcutScan === attempt) shortcutScan = undefined;
      throw error;
    }
    if (!attempt) {
      toast(tabId, view);
    } else if (view?.status !== 'webTotpPending') {
      finishShortcut(attempt, view);
    } else {
      attempt.phase = 'pending';
      if (attempt.view?.status === 'webTotpSaved' || attempt.view?.status === 'webTotpError') {
        finishShortcut(attempt, attempt.view);
      } else if (attempt.view?.status === 'cancelled' && shortcutScan === attempt) {
        shortcutScan = undefined;
      }
    }
    return view;
  }
  function onPasskeyCreated(tabId) {
    if (!Number.isInteger(tabId) || tabId < 0) return;
    void browser.tabs
      .sendMessage(tabId, { action: 'toast', title: t('passkey_saved'), text: '', tone: 'success' }, { frameId: 0 })
      .catch(() => {});
  }
  return { readAppearance, broadcast, onEvent, invalidate, onWebTotp, onPasskeyCreated, scanTotp, webTotpElement };
}

if (globalThis.chrome?.runtime?.onMessage) {
  let handlers;
  let previousState;
  const channel = new NativeChannel({
    onEvent(event) { handlers?.onEvent(event); },
    onState(state) {
      if (previousState?.status === 'ready' && state.status !== 'ready') handlers?.invalidate();
      if (previousState?.pairingId && previousState.pairingId !== state.pairingId) {
        const status = state.status === 'ready' ? 'paired' : state.status === 'pairing' ? 'cancelled' : state.status;
        const message = { action: 'pairingEnded', pairingId: previousState.pairingId, status };
        void Promise.allSettled([chrome.runtime.sendMessage(message), handlers?.broadcast(message)]);
      }
      previousState = state;
    },
  });
  const broker = new AutofillBroker(chrome, channel, {
    onWebTotp(view) { handlers?.onWebTotp(view); },
    onPasskeyCreated(tabId) { handlers?.onPasskeyCreated(tabId); },
  });
  handlers = createWorkerHandlers(chrome, broker);
  const router = createRouter(chrome, broker, channel, handlers.readAppearance);
  chrome.runtime.onConnect?.addListener(port => {
    if (!router.connect(port)) { try { port.disconnect(); } catch { /* Port closed. */ } }
  });
  chrome.runtime.onMessage.addListener((msg, sender, respond) => {
    if (!['field', 'popup', 'appearance', 'focus', 'identity', 'probeQr', 'webTotpElement', 'classifyForms'].includes(msg?.action)) return;
    const pending = msg.action === 'webTotpElement'
      ? handlers.webTotpElement(msg, sender, router)
      : router.message(msg, sender);
    pending.then(respond, () => respond({ status: 'cancelled' }));
    return true;
  });
  for (const source of [
    chrome.webNavigation.onBeforeNavigate,
    chrome.webNavigation.onCommitted,
    chrome.webNavigation.onHistoryStateUpdated,
    chrome.webNavigation.onReferenceFragmentUpdated,
  ]) {
    source.addListener(({ tabId, frameId, url }) => router.navigate(tabId, frameId, url));
  }
  chrome.tabs.onRemoved.addListener((tabId) => router.navigate(tabId, 0, null));
  chrome.tabs.onReplaced.addListener((_, removed) => router.navigate(removed, 0, null));
  chrome.commands.onCommand.addListener((command, tab) => {
    if (command === 'open-accounts') void router.shortcut(tab?.id).catch(() => {});
    if (command === 'scan-totp-qr') void handlers.scanTotp(tab?.id, router).catch(() => {});
  });
  // A known peer reconnects to receive settings and revocations while the vault is locked.
  void channel.connect().catch(() => {});
}
