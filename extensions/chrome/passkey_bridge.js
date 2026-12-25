(() => {
  'use strict';
  const call = Function.prototype.call.bind(Function.prototype.call);
  const NativeEvent = CustomEvent;
  const NativeUint8Array = Uint8Array;
  const jsonParse = JSON.parse;
  const dispatch = document.dispatchEvent.bind(document);
  const add = EventTarget.prototype.addEventListener;
  const getRandomValues = crypto.getRandomValues.bind(crypto);
  const utf8 = new TextEncoder();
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
  const respond = detail => dispatch(new NativeEvent(responseEvent, { detail: { channel, ...detail } }));
  const ready = () => dispatch(new NativeEvent('keeva-passkey-ready', { detail: { channel } }));
  function finish(item, action, extra = {}, cancel = false) {
    if (active !== item) return;
    active = undefined;
    item.host?.remove();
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
  function render(item, view) {
    if (active !== item) return;
    if (!document.documentElement) {
      call(add, document, 'DOMContentLoaded', () => render(item, view), { once: true });
      return;
    }
    if (!item.host) {
      item.host = document.createElement('div');
      item.root = item.host.attachShadow({ mode: 'closed' });
      document.documentElement.appendChild(item.host);
    }
    item.root.replaceChildren();
    const style = document.createElement('style');
    style.textContent = ':host{all:initial!important;position:fixed!important;right:20px!important;top:20px!important;z-index:2147483647!important;font:14px system-ui!important}section{width:min(340px,calc(100vw - 40px));box-sizing:border-box;background:#fff;color:#17202a;border:1px solid #d4dce4;border-radius:16px;padding:18px;box-shadow:0 8px 32px #0003}h2{font-size:17px;margin:0 0 10px}p{overflow-wrap:anywhere;margin:8px 0}button{display:block;width:100%;padding:10px;margin-top:8px;border:1px solid #c5d0dc;border-radius:10px;background:#f5f8fc;color:inherit;text-align:left;font:inherit;cursor:pointer}button:focus-visible{outline:3px solid #3273d9}';
    const panel = document.createElement('section');
    panel.setAttribute('role', 'dialog'); panel.setAttribute('aria-label', 'Keeva 通行密钥');
    const title = document.createElement('h2'); title.textContent = 'Keeva 通行密钥';
    const rp = document.createElement('p');
    const origin = document.createElement('p'); origin.textContent = view.origin ?? location.origin;
    let options;
    try { options = jsonParse(item.requestJson); } catch { options = {}; }
    rp.textContent = view.rpId ?? options.rp?.id ?? options.rpId ?? location.hostname;
    panel.appendChild(title); panel.appendChild(rp); panel.appendChild(origin);
    if (view.status === 'passkeyCandidates') {
      for (const candidate of view.items ?? []) {
        button(item, panel, `${candidate.username || candidate.entryTitle}${candidate.userDisplayName ? ` · ${candidate.userDisplayName}` : ''}`, () => {
          render(item, { status: 'working', rpId: view.rpId, origin: view.origin });
          post(item, { op: 'sign', entryToken: candidate.entryToken });
        });
      }
    } else if (view.status === 'locked') {
      const message = document.createElement('p'); message.textContent = '请在 Keeva 中解锁密码库，或使用浏览器通行密钥。'; panel.appendChild(message);
      button(item, panel, '打开 Keeva 解锁', () => {
        render(item, { status: 'working' });
        post(item, { op: 'unlock' });
      });
    } else {
      const message = document.createElement('p');
      message.textContent = view.status === 'passkeyCreatePending'
        ? '请在 Keeva 主窗口确认保存。注册结果只会在密码库写入并验证后返回。'
        : '正在处理通行密钥请求…';
      panel.appendChild(message);
    }
    button(item, panel, '使用浏览器或安全密钥', () => finish(item, 'fallback', { code: 'userFallback' }, true));
    item.root.appendChild(style); item.root.appendChild(panel);
  }
  call(add, document, 'keeva-passkey-ping', ready);
  call(add, document, requestEvent, event => {
    const detail = event.detail;
    if (!detail || detail.channel !== channel || typeof detail.id !== 'string' || !detail.id || exceedsUtf8Bytes(detail.id, 64)) return;
    if (detail.action === 'cancel') {
      if (active?.id === detail.id) finish(active, null, {}, true);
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
          if (['passkeyCreatePending', 'locked', 'passkeyCandidates'].includes(view.status)) {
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
  call(add, window, 'pagehide', () => { if (active) finish(active, null, {}, true); });
  ready();
})();
