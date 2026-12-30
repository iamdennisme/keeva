(() => {
  'use strict';
  const credentials = navigator.credentials;
  if (!credentials?.create || !credentials?.get) return;
  const call = Function.prototype.call.bind(Function.prototype.call);
  const native = { create: credentials.create.bind(credentials), get: credentials.get.bind(credentials) };
  const NativeEvent = CustomEvent;
  const NativePromise = Promise;
  const promiseResolve = Promise.resolve.bind(Promise);
  const promiseReject = Promise.reject.bind(Promise);
  const promiseThen = Promise.prototype.then;
  const NativeDOMException = DOMException;
  const NativeTypeError = TypeError;
  const NativeArrayBuffer = ArrayBuffer;
  const isArrayBufferView = ArrayBuffer.isView;
  const NativeUint8Array = Uint8Array;
  const jsonParse = JSON.parse;
  const jsonStringify = JSON.stringify;
  const objectCreate = Object.create;
  const objectEntries = Object.entries;
  const objectDefineProperty = Object.defineProperty;
  const fromCharCode = String.fromCharCode;
  const strCharCodeAt = String.prototype.charCodeAt;
  const nativeAtob = atob;
  const nativeBtoa = btoa;
  const nativeSetTimeout = setTimeout;
  const nativeClearTimeout = clearTimeout;
  const isFiniteNumber = Number.isFinite;
  const mathMin = Math.min;
  const getRandomValues = crypto.getRandomValues.bind(crypto);
  const add = EventTarget.prototype.addEventListener;
  const remove = EventTarget.prototype.removeEventListener;
  const stopImmediate = typeof Event === 'function' ? Event.prototype.stopImmediatePropagation : null;
  const dispatch = document.dispatchEvent.bind(document);
  const HEX = '0123456789abcdef';
  let ready = false, channel = null, requestEvent = null, responseEvent = null, active, conditional;
  const randomId = () => {
    const bytes = new NativeUint8Array(16);
    getRandomValues(bytes);
    let out = '';
    for (let i = 0; i < bytes.length; i++) {
      const byte = bytes[i];
      out += HEX[byte >> 4] + HEX[byte & 15];
    }
    return out;
  };
  const copyArray = items => {
    const out = [];
    for (let i = 0; i < items.length; i++) {
      objectDefineProperty(out, i, { value: items[i], enumerable: true, writable: true, configurable: true });
    }
    return out;
  };
  const send = detail => {
    if (!channel || !requestEvent) return;
    dispatch(new NativeEvent(requestEvent, { detail: { channel, ...detail } }));
  };
  const clone = value => jsonParse(jsonStringify(value));
  const binary = value => {
    let b64 = '';
    for (let i = 0; i < value.length; i++) {
      const ch = value[i];
      b64 += ch === '-' ? '+' : ch === '_' ? '/' : ch;
    }
    const decoded = nativeAtob(b64);
    const bytes = new NativeUint8Array(decoded.length);
    for (let i = 0; i < decoded.length; i++) bytes[i] = call(strCharCodeAt, decoded, i);
    return bytes.buffer;
  };
  const encode = value => {
    const bytes = isArrayBufferView(value) ? new NativeUint8Array(value.buffer, value.byteOffset, value.byteLength)
      : value instanceof NativeArrayBuffer ? new NativeUint8Array(value) : null;
    if (!bytes) throw new NativeTypeError('Expected BufferSource');
    let text = '';
    for (let i = 0; i < bytes.length; i++) text += fromCharCode(bytes[i]);
    const raw = nativeBtoa(text);
    let out = '';
    for (let i = 0; i < raw.length; i++) {
      const ch = raw[i];
      if (ch === '=') break;
      out += ch === '+' ? '-' : ch === '/' ? '_' : ch;
    }
    return out;
  };
  function sanitizeExtensions(kind, ext) {
    if (!ext || typeof ext !== 'object') return undefined;
    const out = objectCreate(null);
    let hasAny = false;
    if (ext.credProps === true) {
      out.credProps = true;
      hasAny = true;
    }
    if (ext.enforceCredentialProtectionPolicy === true) {
      out.enforceCredentialProtectionPolicy = true;
      hasAny = true;
    }
    if (ext.payment && typeof ext.payment === 'object' && ext.payment.isPayment === true) {
      const payment = objectCreate(null);
      payment.isPayment = true;
      out.payment = payment;
      hasAny = true;
    }
    if (ext.largeBlob && typeof ext.largeBlob === 'object') {
      const lb = objectCreate(null);
      let hasLb = false;
      if (kind === 'create' && typeof ext.largeBlob.support === 'string') {
        lb.support = ext.largeBlob.support;
        hasLb = true;
      } else if (kind === 'get') {
        if (ext.largeBlob.read === true) {
          lb.read = true;
          hasLb = true;
        }
        if (ext.largeBlob.write != null) {
          lb.write = true;
          hasLb = true;
        }
      }
      if (hasLb) {
        out.largeBlob = lb;
        hasAny = true;
      }
    }
    if (kind === 'get' && ext.prf && typeof ext.prf === 'object') {
      const prf = objectCreate(null);
      let hasPrf = false;
      if (ext.prf.eval != null) {
        prf.eval = true;
        hasPrf = true;
      }
      if (ext.prf.evalByCredential != null) {
        prf.evalByCredential = true;
        hasPrf = true;
      }
      if (hasPrf) {
        out.prf = prf;
        hasAny = true;
      }
    }
    return hasAny ? out : undefined;
  }
  function serialize(kind, options) {
    const key = options.publicKey;
    const value = { ...key, challenge: encode(key.challenge) };
    const sanitizedExtensions = sanitizeExtensions(kind, key.extensions);
    if (sanitizedExtensions) value.extensions = sanitizedExtensions;
    else delete value.extensions;
    const descriptors = items => {
      const out = [];
      for (let i = 0; i < items.length; i++) {
        const item = items[i];
        objectDefineProperty(out, i, {
          value: { ...item, id: encode(item.id) },
          enumerable: true,
          writable: true,
          configurable: true,
        });
      }
      return out;
    };
    if (kind === 'create') {
      value.rp = { ...key.rp, id: key.rp?.id ?? location.hostname };
      value.user = { ...key.user, id: encode(key.user.id) };
      if (key.excludeCredentials) value.excludeCredentials = descriptors(key.excludeCredentials);
    } else {
      value.rpId = key.rpId ?? location.hostname;
      if (key.allowCredentials) value.allowCredentials = descriptors(key.allowCredentials);
    }
    return jsonStringify(value);
  }
  function facade(json, kind) {
    const data = jsonParse(json), source = data.response;
    if (data.type !== 'public-key' || typeof data.id !== 'string' || !source) throw new NativeTypeError('Invalid credential');
    const prototype = kind === 'create' ? AuthenticatorAttestationResponse.prototype : AuthenticatorAssertionResponse.prototype;
    const response = objectCreate(prototype);
    const fields = { clientDataJSON: binary(source.clientDataJSON) };
    if (kind === 'create') {
      fields.attestationObject = binary(source.attestationObject);
      fields.getTransports = () => copyArray(source.transports ?? []);
      fields.getAuthenticatorData = () => binary(source.authenticatorData);
      fields.getPublicKey = () => source.publicKey ? binary(source.publicKey) : null;
      fields.getPublicKeyAlgorithm = () => source.publicKeyAlgorithm;
    } else {
      fields.authenticatorData = binary(source.authenticatorData);
      fields.signature = binary(source.signature);
      fields.userHandle = source.userHandle == null ? null : binary(source.userHandle);
    }
    const fieldEntries = objectEntries(fields);
    for (let i = 0; i < fieldEntries.length; i++) {
      objectDefineProperty(response, fieldEntries[i][0], { value: fieldEntries[i][1], enumerable: true });
    }
    const credential = objectCreate(PublicKeyCredential.prototype);
    const values = { id: data.id, rawId: binary(data.rawId), type: 'public-key', response,
      authenticatorAttachment: data.authenticatorAttachment ?? 'platform',
      getClientExtensionResults: () => clone(data.clientExtensionResults ?? {}), toJSON: () => clone(data) };
    const valueEntries = objectEntries(values);
    for (let i = 0; i < valueEntries.length; i++) {
      objectDefineProperty(credential, valueEntries[i][0], { value: valueEntries[i][1], enumerable: true });
    }
    return credential;
  }
  function hasMandatoryUnsupportedExtension(kind, ext) {
    if (!ext || typeof ext !== 'object') return false;
    if (ext.payment && typeof ext.payment === 'object' && ext.payment.isPayment === true) {
      return true;
    }
    if (kind === 'create') {
      if (ext.largeBlob && typeof ext.largeBlob === 'object' && ext.largeBlob.support === 'required') {
        return true;
      }
      if (ext.enforceCredentialProtectionPolicy === true) return true;
      return false;
    }
    if (
      ext.largeBlob &&
      typeof ext.largeBlob === 'object' &&
      (ext.largeBlob.read === true || ext.largeBlob.write != null)
    ) {
      return true;
    }
    if (
      ext.prf &&
      typeof ext.prf === 'object' &&
      (ext.prf.eval != null || ext.prf.evalByCredential != null)
    ) {
      return true;
    }
    return false;
  }
  function supported(kind, options) {
    const conditionalOk = kind === 'get' || options?.mediation !== 'conditional';
    return options?.publicKey && conditionalOk &&
      options.publicKey.authenticatorSelection?.authenticatorAttachment !== 'cross-platform' &&
      !hasMandatoryUnsupportedExtension(kind, options.publicKey.extensions);
  }
  function interceptConditional(options) {
    if (options.signal?.aborted) return promiseReject(new NativeDOMException('Aborted', 'AbortError'));
    if (!ready || conditional) return native.get(options);
    let requestJson;
    try { requestJson = serialize('get', options); } catch { return native.get(options); }
    return new NativePromise((resolve, reject) => {
      const item = { id: randomId(), kind: 'get', resolve, reject, signal: options.signal };
      const cleanup = () => {
        if (item.signal) call(remove, item.signal, 'abort', item.abort);
        if (conditional === item) conditional = undefined;
      };
      item.fallback = () => {
        if (conditional !== item) return;
        send({ id: item.id, action: 'conditionalCancel' });
        cleanup();
        call(promiseThen, call(promiseThen, promiseResolve(), () => native.get(options)), resolve, reject);
      };
      item.rejectError = exception => {
        if (conditional !== item) return;
        send({ id: item.id, action: 'conditionalCancel' });
        cleanup();
        reject(new NativeDOMException('Keeva could not complete this request', exception || 'NotAllowedError'));
      };
      item.abort = () => {
        if (conditional !== item) return;
        send({ id: item.id, action: 'conditionalCancel' }); cleanup();
        reject(new NativeDOMException('Aborted', 'AbortError'));
      };
      item.result = json => {
        if (conditional !== item) return;
        try { const value = facade(json, 'get'); cleanup(); resolve(value); }
        catch {
          cleanup();
          reject(new NativeDOMException('Keeva returned an invalid credential response', 'UnknownError'));
        }
      };
      conditional = item;
      if (item.signal) call(add, item.signal, 'abort', item.abort, { once: true });
      send({ id: item.id, action: 'conditionalBegin', kind: 'assert', requestJson });
    });
  }
  function intercept(kind, options) {
    if (!supported(kind, options)) return native[kind](options);
    if (kind === 'get' && options.mediation === 'conditional') return interceptConditional(options);
    if (options.signal?.aborted) return promiseReject(new NativeDOMException('Aborted', 'AbortError'));
    if (!ready || active) return native[kind](options);
    let requestJson;
    try { requestJson = serialize(kind, options); } catch { return native[kind](options); }
    return new NativePromise((resolve, reject) => {
      const item = { id: randomId(), kind, resolve, reject, signal: options.signal };
      const cleanup = () => {
        nativeClearTimeout(item.timer);
        if (item.signal) call(remove, item.signal, 'abort', item.abort);
        if (active === item) active = undefined;
      };
      item.fallback = () => {
        if (active !== item) return;
        send({ id: item.id, action: 'cancel' });
        cleanup();
        call(promiseThen, call(promiseThen, promiseResolve(), () => native[kind](options)), resolve, reject);
      };
      item.rejectError = exception => {
        if (active !== item) return;
        send({ id: item.id, action: 'cancel' });
        cleanup();
        reject(new NativeDOMException('Keeva could not complete this request', exception || 'NotAllowedError'));
      };
      item.abort = () => {
        if (active !== item) return;
        send({ id: item.id, action: 'cancel' }); cleanup();
        reject(new NativeDOMException('Aborted', 'AbortError'));
      };
      item.result = json => {
        if (active !== item) return;
        try { const value = facade(json, kind); cleanup(); resolve(value); }
        catch {
          cleanup();
          reject(new NativeDOMException('Keeva returned an invalid credential response', 'UnknownError'));
        }
      };
      active = item;
      if (item.signal) call(add, item.signal, 'abort', item.abort, { once: true });
      const timeout = isFiniteNumber(options.publicKey.timeout) && options.publicKey.timeout > 0
        ? mathMin(options.publicKey.timeout, 60000) : 60000;
      item.timer = nativeSetTimeout(() => item.rejectError('NotAllowedError'), timeout);
      send({ id: item.id, action: 'begin', kind: kind === 'get' ? 'assert' : 'create', requestJson });
    });
  }
  const onResponse = event => {
    const detail = event.detail;
    if (detail?.channel !== channel) return;
    const target = detail.id === active?.id ? active : detail.id === conditional?.id ? conditional : undefined;
    if (!target) return;
    if (detail.action === 'result' && typeof detail.responseJson === 'string') target.result(detail.responseJson);
    else if (detail.action === 'reject') target.rejectError(detail.exception);
    else if (detail.action === 'fallback') target.fallback();
  };
  call(add, document, 'keeva-passkey-ready', event => {
    if (stopImmediate) call(stopImmediate, event);
    const nextChannel = event?.detail?.channel;
    if (typeof nextChannel !== 'string' || !nextChannel || nextChannel.length > 64) return;
    if (channel && channel !== nextChannel) return;
    if (!channel) {
      channel = nextChannel;
      requestEvent = `keeva-passkey-request:${channel}`;
      responseEvent = `keeva-passkey-response:${channel}`;
      call(add, document, responseEvent, onResponse);
    }
    ready = true;
  });
  call(add, window, 'pageshow', () => dispatch(new NativeEvent('keeva-passkey-ping')));
  call(add, window, 'pagehide', () => { ready = false; active?.abort(); conditional?.abort(); });
  dispatch(new NativeEvent('keeva-passkey-ping'));
  objectDefineProperty(credentials, 'create', { configurable: true, writable: true, value: options => intercept('create', options) });
  objectDefineProperty(credentials, 'get', { configurable: true, writable: true, value: options => intercept('get', options) });
})();
