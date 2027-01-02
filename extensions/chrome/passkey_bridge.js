(() => {
  'use strict';
  const t = (key, subs) => globalThis.KeevaI18n?.t(key, subs) ?? (globalThis.chrome?.i18n?.getMessage?.(key, subs) || key);
  const call = Function.prototype.call.bind(Function.prototype.call);
  const NativeEvent = CustomEvent;
  const NativeUint8Array = Uint8Array;
  const jsonParse = JSON.parse;
  const dispatch = document.dispatchEvent.bind(document);
  const add = EventTarget.prototype.addEventListener;
  const getRandomValues = crypto.getRandomValues.bind(crypto);
  const utf8 = new TextEncoder();
  const dateNow = Date.now;
  const HEX = '0123456789abcdef';
  const createChannel = () => {
    const bytes = new NativeUint8Array(16);
    getRandomValues(bytes);
    let out = '';
    for (let i = 0; i < bytes.length; i++) {
      const byte = bytes[i];
      out += HEX[byte >> 4] + HEX[byte & 15];
    }
    return out;
  };
  const channel = createChannel();
  const requestEvent = `keeva-passkey-request:${channel}`;
  const responseEvent = `keeva-passkey-response:${channel}`;
  const exceedsUtf8Bytes = (text, maxBytes) => {
    if (text.length > maxBytes) return true;
    if (text.length * 3 <= maxBytes) return false;
    return utf8.encode(text).length > maxBytes;
  };
  let active;
  let conditionalItem;
  const conditionalListeners = new Set();
  const notifyConditional = () => {
    for (const listener of [...conditionalListeners]) {
      try { listener(); } catch { /* Listener error ignored. */ }
    }
  };
  const closeConditionalPort = item => {
    const port = item?.port;
    if (!port) return;
    item.port = null;
    try { port.disconnect(); } catch { /* Port closed. */ }
  };
  const resolveConditionalWaiters = (item, value) => {
    if (!item?.refreshWaiters?.length) return;
    const waiters = item.refreshWaiters;
    item.refreshWaiters = [];
    for (const resolve of waiters) resolve(value);
  };
  function finishConditional(item, action, extra = {}, cancel = false) {
    if (conditionalItem !== item) return;
    conditionalItem = undefined;
    item.refreshing = false;
    const port = item.port;
    item.port = null;
    if (cancel && port) { try { port.postMessage({ op: 'cancel' }); } catch { /* Port closed. */ } }
    if (port) { try { port.disconnect(); } catch { /* Port closed. */ } }
    resolveConditionalWaiters(item, null);
    if (item.signWaiter) {
      const resolveSign = item.signWaiter;
      item.signWaiter = null;
      resolveSign(action === 'result' ? { status: 'filled' } : { status: 'cancelled' });
    }
    notifyConditional();
    if (action) respond({ id: item.id, action, ...extra });
  }
  function openConditionalPort(item, isRefresh) {
    if (conditionalItem !== item) return;
    if (isRefresh) item.refreshing = true;
    closeConditionalPort(item);
    let port;
    try { port = chrome.runtime.connect({ name: 'keeva-passkey' }); }
    catch { finishConditional(item, 'fallback', { code: 'unavailable' }); return; }
    item.port = port;
    port.onDisconnect.addListener(() => {
      if (conditionalItem !== item || item.port !== port) return;
      item.port = null;
      item.refreshing = false;
      if (item.signing) {
        finishConditional(item, 'reject', { code: 'cancelled', exception: 'NotAllowedError' });
      } else if (!item.hasCandidates || item.refreshWaiters.length > 0) {
        finishConditional(item, 'fallback', { code: 'unavailable' });
      }
    });
    port.onMessage.addListener(message => {
      if (conditionalItem !== item || item.port !== port || message?.action !== 'passkeyStatus') return;
      const view = message.view;
      if (!view) return;
      if (view.status === 'passkeyCandidates') {
        item.refreshing = false;
        const items = Array.isArray(view.items) ? view.items : [];
        if (!items.length) {
          finishConditional(item, 'fallback', { code: 'noMatchingCredential' });
          return;
        }
        item.rpId = view.rpId;
        item.origin = view.origin;
        item.items = items;
        item.readyAt = dateNow();
        item.hasCandidates = true;
        resolveConditionalWaiters(item, { rpId: item.rpId, origin: item.origin, items: item.items });
        notifyConditional();
      } else if (view.status === 'passkeySigned' && typeof view.responseJson === 'string') {
        finishConditional(item, 'result', { responseJson: view.responseJson });
      } else if (view.status === 'locked') {
        finishConditional(item, 'fallback', { code: 'locked' });
      } else if (view.status === 'error') {
        item.refreshing = false;
        if (item.signing) {
          finishConditional(item, 'reject', {
            code: view.code,
            ...(view.exception ? { exception: view.exception } : {}),
          });
        } else if (!item.hasCandidates || item.refreshWaiters.length > 0) {
          const action = view.disposition === 'fallback' ? 'fallback' : 'reject';
          finishConditional(item, action, {
            code: view.code,
            ...(view.exception ? { exception: view.exception } : {}),
          });
        } else if (view.code === 'expired') {
          closeConditionalPort(item);
        } else {
          finishConditional(item, 'fallback', { code: view.code });
        }
      }
    });
    try { port.postMessage({ op: 'begin', kind: 'assert', requestJson: item.requestJson }); }
    catch { finishConditional(item, 'fallback', { code: 'unavailable' }); }
  }
  const conditionalApi = Object.freeze({
    isAvailable: () => Boolean(conditionalItem?.hasCandidates && !conditionalItem.signing),
    refresh: () => {
      const item = conditionalItem;
      if (!item || !item.hasCandidates || item.signing) return Promise.resolve(null);
      if (item.port && !item.refreshing && dateNow() - item.readyAt < 45000) {
        return Promise.resolve({ rpId: item.rpId, origin: item.origin, items: item.items });
      }
      return new Promise(resolve => {
        item.refreshWaiters.push(resolve);
        if (!item.refreshing) openConditionalPort(item, true);
      });
    },
    sign: async entryToken => {
      const item = conditionalItem;
      if (!item || !item.hasCandidates || item.signing || typeof entryToken !== 'string') {
        return { status: 'cancelled' };
      }
      const prev = item.items.find(candidate => candidate.entryToken === entryToken);
      const snapshot = !item.port || dateNow() - item.readyAt >= 45000
        ? await conditionalApi.refresh()
        : { items: item.items };
      if (!snapshot || conditionalItem !== item || !item.port || item.signing) {
        return { status: 'cancelled' };
      }
      const target = snapshot.items.find(candidate => candidate.entryToken === entryToken) ||
        (prev?.username ? snapshot.items.find(candidate => candidate.username === prev.username) : undefined);
      if (!target) return { status: 'cancelled' };
      item.signing = true;
      notifyConditional();
      return new Promise(resolve => {
        item.signWaiter = resolve;
        try { item.port.postMessage({ op: 'sign', entryToken: target.entryToken }); }
        catch { finishConditional(item, 'reject', { code: 'cancelled', exception: 'NotAllowedError' }); }
      });
    },
    subscribe: listener => {
      if (typeof listener !== 'function') return () => {};
      conditionalListeners.add(listener);
      return () => conditionalListeners.delete(listener);
    },
  });
  globalThis.KeevaPasskeyConditional = conditionalApi;
  // Firefox isolates content-script objects from MAIN world via Gecko Xray wrappers;
  // cloneInto exposes plain event details safely to passkey_page.js in MAIN world.
  const toPageDetail = data => {
    if (typeof cloneInto === 'function' && document.defaultView) {
      return cloneInto(data, document.defaultView);
    }
    return data;
  };
  const respond = detail => dispatch(new NativeEvent(responseEvent, { detail: toPageDetail({ channel, ...detail }) }));
  const ready = () => dispatch(new NativeEvent('keeva-passkey-ready', { detail: toPageDetail({ channel }) }));
  function finish(item, action, extra = {}, cancel = false) {
    if (active !== item) return;
    active = undefined;
    item.host?.remove();
    if (item.priorFocus?.isConnected) {
      try { item.priorFocus.focus({ preventScroll: true }); } catch { /* Focus restore failed. */ }
    }
    if (cancel) { try { item.port?.postMessage({ op: 'cancel' }); } catch { /* Port closed. */ } }
    try { item.port?.disconnect(); } catch { /* Port closed. */ }
    if (action) respond({ id: item.id, action, ...extra });
  }
  function post(item, message) {
    try {
      item.port.postMessage(message);
      return true;
    } catch {
      if (item.engaged) finish(item, 'reject', { code: 'cancelled', exception: 'NotAllowedError' });
      else finish(item, 'fallback', { code: 'unavailable' });
      return false;
    }
  }
  function button(item, parent, label, callback) {
    const node = document.createElement('button');
    node.type = 'button'; node.textContent = label;
    node.addEventListener('click', event => {
      if (event.isTrusted !== true || active !== item) return;
      callback();
    });
    parent.appendChild(node);
    return node;
  }
  function cancelActive(item) {
    if (active !== item) return;
    if (item.engaged) finish(item, 'reject', { code: 'cancelled', exception: 'NotAllowedError' }, true);
    else finish(item, 'fallback', { code: 'cancelled' }, true);
  }
  function render(item, view) {
    if (active !== item) return;
    if (!document.documentElement) {
      call(add, document, 'DOMContentLoaded', () => render(item, view), { once: true });
      return;
    }
    if (!item.host) {
      item.priorFocus = document.activeElement;
      item.host = document.createElement('div');
      item.root = item.host.attachShadow({ mode: 'closed' });
      document.documentElement.appendChild(item.host);
    }
    item.root.replaceChildren();
    let options;
    try { options = jsonParse(item.requestJson); } catch { options = {}; }
    const rpId = view.rpId ?? options.rp?.id ?? options.rpId ?? location.hostname;
    const style = document.createElement('style');
    const sharedCss = globalThis.KeevaAssets?.css || '';
    style.textContent = `:host{all:initial!important;position:fixed!important;right:20px!important;top:20px!important;z-index:2147483647!important;width:min(304px,calc(100vw - 40px))!important;max-height:min(540px,85vh)!important}${sharedCss}`;
    item.root.appendChild(style);
    if (typeof globalThis.KeevaUIViews?.renderPasskeyPanel === 'function') {
      const panel = globalThis.KeevaUIViews.renderPasskeyPanel(document, view, {
        rpId,
        onClose: () => cancelActive(item),
        onSelect: candidate => {
          if (active !== item) return;
          render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
          post(item, { op: 'sign', entryToken: candidate.entryToken });
        },
        onUnlock: (params) => {
          if (active !== item) return;
          render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
          post(item, params?.openWindow === true ? { op: 'unlock', openWindow: true } : { op: 'unlock' });
        },
        onCreateConfirm: () => {
          if (active !== item) return;
          render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
          post(item, { op: 'createConfirm' });
        },
      });
      item.root.appendChild(panel);
      const firstFocus =
        panel.querySelector?.('button.kl-candidate') ||
        panel.querySelector?.('button.kl-primary') ||
        panel.querySelector?.('button:not(:disabled)') ||
        panel;
      globalThis.KeevaUIViews.focusElement?.(firstFocus);
      return;
    }
    const panel = document.createElement('section');
    panel.setAttribute('role', 'dialog'); panel.setAttribute('aria-label', t('group_passkey'));
    const close = button(item, panel, t('close'), () => cancelActive(item));
    close.setAttribute('aria-label', t('close'));
    const title = document.createElement('h2'); title.textContent = view.status === 'passkeyCreateReady' ? t('passkey_save_title') : t('group_passkey');
    const rp = document.createElement('p'); rp.textContent = rpId;
    panel.appendChild(title); panel.appendChild(rp);
    if (view.status === 'passkeyCandidates') {
      for (const candidate of view.items ?? []) {
        button(item, panel, `${candidate.username || candidate.entryTitle}${candidate.userDisplayName ? ` · ${candidate.userDisplayName}` : ''}`, () => {
          render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
          post(item, { op: 'sign', entryToken: candidate.entryToken });
        });
      }
    } else if (view.status === 'passkeyCreateReady') {
      const account = document.createElement('p');
      account.textContent = view.username || view.userDisplayName || '';
      panel.appendChild(account);
      button(item, panel, t('save'), () => {
        render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
        post(item, { op: 'createConfirm' });
      });
    } else if (view.status === 'locked') {
      const message = document.createElement('p'); message.textContent = t('status_locked_title'); panel.appendChild(message);
      button(item, panel, t('unlock_keeva'), () => {
        render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
        post(item, { op: 'unlock' });
      });
      button(item, panel, t('open_keeva'), () => {
        render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
        post(item, { op: 'unlock', openWindow: true });
      });
    } else {
      const message = document.createElement('p');
      message.textContent = view.status === 'passkeyCreatePending' ? t('passkey_confirm_in_keeva') : t('waiting_verifying');
      panel.appendChild(message);
    }
    item.root.appendChild(panel);
  }
  call(add, document, 'keeva-passkey-ping', ready);
  call(add, document, requestEvent, event => {
    const detail = event.detail;
    if (!detail || detail.channel !== channel || typeof detail.id !== 'string' || !detail.id || exceedsUtf8Bytes(detail.id, 64)) return;
    if (detail.action === 'cancel') {
      if (active?.id === detail.id) finish(active, null, {}, true);
      return;
    }
    if (detail.action === 'conditionalCancel') {
      if (conditionalItem?.id === detail.id) finishConditional(conditionalItem, null, {}, true);
      return;
    }
    if (detail.action === 'conditionalBegin') {
      if (
        detail.kind !== 'assert' ||
        typeof detail.requestJson !== 'string' ||
        !detail.requestJson ||
        exceedsUtf8Bytes(detail.requestJson, 65519)
      ) {
        respond({ id: detail.id, action: 'fallback', code: 'invalidRequest' }); return;
      }
      if (conditionalItem) { respond({ id: detail.id, action: 'fallback', code: 'busy' }); return; }
      const item = {
        id: detail.id, requestJson: detail.requestJson, hasCandidates: false,
        signing: false, refreshing: false, readyAt: 0, items: [], refreshWaiters: [], signWaiter: null, port: null,
      };
      conditionalItem = item;
      openConditionalPort(item, false);
      return;
    }
    if (detail.action !== 'begin') return;
    if (
      !['assert', 'create'].includes(detail.kind) ||
      typeof detail.requestJson !== 'string' ||
      !detail.requestJson ||
      exceedsUtf8Bytes(detail.requestJson, 65519)
    ) {
      respond({ id: detail.id, action: 'fallback', code: 'invalidRequest' }); return;
    }
    if (active) { respond({ id: detail.id, action: 'fallback', code: 'busy' }); return; }
    const item = { id: detail.id, requestJson: detail.requestJson, engaged: false };
    active = item;
    try {
      item.port = chrome.runtime.connect({ name: 'keeva-passkey' });
      item.port.onDisconnect.addListener(() => {
        if (item.engaged) finish(item, 'reject', { code: 'cancelled', exception: 'NotAllowedError' });
        else finish(item, 'fallback', { code: 'unavailable' });
      });
      item.port.onMessage.addListener(message => {
        if (active !== item || message?.action !== 'passkeyStatus') return;
        const view = message.view;
        if (!view) return;
        if (['passkeyCreated', 'passkeySigned'].includes(view.status) && typeof view.responseJson === 'string') {
          finish(item, 'result', { responseJson: view.responseJson });
        } else if (view.status === 'error') {
          const action = !item.engaged && view.disposition === 'fallback' ? 'fallback' : 'reject';
          finish(item, action, {
            code: view.code,
            ...(view.exception ? { exception: view.exception } : {}),
          });
        } else {
          if (['passkeyCreateReady', 'passkeyCreatePending', 'locked', 'passkeyCandidates'].includes(view.status)) {
            item.engaged = true;
          }
          render(item, view);
        }
      });
      render(item, { status: 'working' });
      item.port.postMessage({ op: 'begin', kind: detail.kind, requestJson: detail.requestJson });
    } catch { finish(item, 'fallback', { code: 'unavailable' }, true); }
  });
  call(add, window, 'pageshow', ready);
  call(add, window, 'pagehide', () => {
    if (active) finish(active, null, {}, true);
    if (conditionalItem) finishConditional(conditionalItem, null, {}, true);
  });
  ready();
})();
