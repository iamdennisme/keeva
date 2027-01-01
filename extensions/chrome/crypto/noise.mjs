const empty = new Uint8Array();
const decodeUtf8 = new TextDecoder('utf-8', { fatal: true });
const encodeUtf8 = new TextEncoder();
const MAX_WEB_GROUPS = 64;
const MAX_WEB_FIELDS = 128;

let modulePromise;
let utilityInstancePromise;
let loadedUtilityApi;
let cachedConfig;

function deepFreeze(value) {
  if (value && typeof value === 'object' && !Object.isFrozen(value)) {
    Object.freeze(value);
    for (const child of Object.values(value)) deepFreeze(child);
  }
  return value;
}

function loadNoiseModule() {
  if (!modulePromise) {
    const pending = (async () => {
      const resource = await fetch(new URL('./noise.wasm', import.meta.url), { redirect: 'error' });
      if (!resource.ok) throw new Error('Noise module unavailable');
      if (typeof WebAssembly.compileStreaming === 'function' && typeof resource.clone === 'function') {
        try {
          return await WebAssembly.compileStreaming(resource.clone());
        } catch {
          // Fall back when the host response lacks application/wasm MIME (e.g. test fixtures).
        }
      }
      return WebAssembly.compile(await resource.arrayBuffer());
    })().catch((error) => {
      if (modulePromise === pending) modulePromise = undefined;
      throw error;
    });
    modulePromise = pending;
  }
  return modulePromise;
}

async function instantiateModule() {
  const module = await loadNoiseModule();
  let api;
  const instance = await WebAssembly.instantiate(module, {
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

function loadUtilityInstance() {
  if (!utilityInstancePromise) {
    const pending = instantiateModule()
      .then((api) => {
        loadedUtilityApi = api;
        return api;
      })
      .catch((error) => {
        if (utilityInstancePromise === pending) utilityInstancePromise = undefined;
        throw error;
      });
    utilityInstancePromise = pending;
  }
  return utilityInstancePromise;
}

function readProtocolConfigFromApi(api) {
  const len = api.protocol_config();
  if (len <= 0) throw new Error('Protocol config unavailable');
  const outputPtr = api.noise_output();
  try {
    const bytes = new Uint8Array(api.memory.buffer, outputPtr, len);
    cachedConfig = deepFreeze(JSON.parse(decodeUtf8.decode(bytes)));
    return cachedConfig;
  } finally {
    new Uint8Array(api.memory.buffer, outputPtr, len).fill(0);
  }
}

export async function loadProtocolConfig() {
  if (cachedConfig) return cachedConfig;
  const api = await loadUtilityInstance();
  return cachedConfig ?? readProtocolConfigFromApi(api);
}

export function getLoadedProtocolConfig() {
  if (!cachedConfig) {
    throw new Error('Protocol config not loaded; call ensureProtocolConfig() first');
  }
  return cachedConfig;
}

function truncateUtf8(value, maxBytes) {
  const raw = encodeUtf8.encode(typeof value === 'string' ? value : '');
  if (raw.length <= maxBytes) return raw;
  let end = maxBytes;
  while (end > 0 && (raw[end] & 0xc0) === 0x80) end--;
  return raw.subarray(0, end);
}

function emptyInspection(groupCount) {
  return {
    groups: Array.from({ length: groupCount }, () => ({
      username: null,
      password: null,
      totp: null,
      totpCells: null,
      explicitTotp: [],
    })),
    fallback: null,
  };
}

function emptyCaptureInspection() {
  return {
    kind: 'none',
    username: null,
    currentPassword: null,
    newPassword: null,
    confirmPassword: null,
  };
}

function createFrameEncoder() {
  const chunks = [];
  let total = 0;
  const pushU16 = (val) => { chunks.push({ kind: 'u16', val }); total += 2; };
  const pushU8 = (val) => { chunks.push({ kind: 'u8', val }); total += 1; };
  const pushI32 = (val) => { chunks.push({ kind: 'i32', val }); total += 4; };
  const pushStr = (value, maxBytes) => {
    const bytes = truncateUtf8(value, maxBytes);
    chunks.push({ kind: 'str', bytes });
    total += 2 + bytes.length;
  };
  const pushField = (field) => {
    pushStr(field?.type, 64);
    pushStr(field?.autocomplete, 128);
    pushStr(field?.hints, 512);
    pushStr(field?.inputMode, 64);
    pushStr(field?.pattern, 512);
    const maxLen = Number(field?.maxLength);
    pushI32(Number.isInteger(maxLen) ? maxLen : -1);
  };
  const pushGroup = (group) => {
    const labels = Array.isArray(group?.context?.controlLabels)
      ? group.context.controlLabels.slice(0, MAX_WEB_FIELDS)
      : [];
    const meta = Array.isArray(group?.context?.ownerMeta)
      ? group.context.ownerMeta.slice(0, MAX_WEB_FIELDS)
      : [];
    const fields = Array.isArray(group?.fields)
      ? group.fields.slice(0, MAX_WEB_FIELDS)
      : [];
    pushStr(group?.context?.path, 512);
    pushU16(labels.length);
    for (const label of labels) pushStr(label, 512);
    pushU16(meta.length);
    for (const item of meta) pushStr(item, 512);
    pushU16(fields.length);
    for (const field of fields) pushField(field);
  };
  const writeTo = (memory, inputPtr) => {
    const memoryBytes = new Uint8Array(memory.buffer);
    const view = new DataView(memory.buffer);
    let offset = inputPtr;
    for (const chunk of chunks) {
      if (chunk.kind === 'u16') {
        view.setUint16(offset, chunk.val, true);
        offset += 2;
      } else if (chunk.kind === 'u8') {
        view.setUint8(offset, chunk.val);
        offset += 1;
      } else if (chunk.kind === 'i32') {
        view.setInt32(offset, chunk.val, true);
        offset += 4;
      } else {
        view.setUint16(offset, chunk.bytes.length, true);
        offset += 2;
        memoryBytes.set(chunk.bytes, offset);
        offset += chunk.bytes.length;
      }
    }
  };
  return { pushU16, pushU8, pushField, pushGroup, writeTo, get total() { return total; } };
}

export async function inspectWebForms({ groups = [], fallbackField = null } = {}) {
  if (!Array.isArray(groups) || groups.length > MAX_WEB_GROUPS) {
    return emptyInspection(0);
  }
  const api = await loadUtilityInstance();
  const config = cachedConfig ?? readProtocolConfigFromApi(api);
  const maxPacket = config.MAX_NOISE_BYTES;

  const encoder = createFrameEncoder();
  encoder.pushU16(groups.length);
  for (const group of groups) encoder.pushGroup(group);
  if (fallbackField && typeof fallbackField === 'object') {
    encoder.pushU8(1);
    encoder.pushField(fallbackField);
  } else {
    encoder.pushU8(0);
  }
  const total = encoder.total;
  if (total > maxPacket) {
    return emptyInspection(groups.length);
  }

  const inputPtr = api.noise_input();
  const outputPtr = api.noise_output();
  let outLen = -1;
  try {
    encoder.writeTo(api.memory, inputPtr);
    if (typeof api.inspect_web_forms !== 'function') {
      throw new Error('WASM module missing inspect_web_forms export; rebuild noise.wasm');
    }
    outLen = api.inspect_web_forms(total);
    if (outLen <= 0) return emptyInspection(groups.length);
    return JSON.parse(decodeUtf8.decode(new Uint8Array(api.memory.buffer, outputPtr, outLen)));
  } finally {
    new Uint8Array(api.memory.buffer, inputPtr, total).fill(0);
    new Uint8Array(api.memory.buffer, outputPtr, outLen > 0 ? outLen : 0).fill(0);
  }
}

export async function inspectWebCaptureForm(group) {
  if (!group || typeof group !== 'object') {
    return emptyCaptureInspection();
  }
  const api = await loadUtilityInstance();
  const config = cachedConfig ?? readProtocolConfigFromApi(api);
  const maxPacket = config.MAX_NOISE_BYTES;

  const encoder = createFrameEncoder();
  encoder.pushGroup(group);
  const total = encoder.total;
  if (total > maxPacket) {
    return emptyCaptureInspection();
  }

  const inputPtr = api.noise_input();
  const outputPtr = api.noise_output();
  let outLen = -1;
  try {
    encoder.writeTo(api.memory, inputPtr);
    if (typeof api.inspect_web_capture_form !== 'function') {
      throw new Error('WASM module missing inspect_web_capture_form export; rebuild noise.wasm');
    }
    outLen = api.inspect_web_capture_form(total);
    if (outLen <= 0) return emptyCaptureInspection();
    return JSON.parse(decodeUtf8.decode(new Uint8Array(api.memory.buffer, outputPtr, outLen)));
  } finally {
    new Uint8Array(api.memory.buffer, inputPtr, total).fill(0);
    new Uint8Array(api.memory.buffer, outputPtr, outLen > 0 ? outLen : 0).fill(0);
  }
}

export async function probeTotpQr(luma, width, height) {
  if (
    !(luma instanceof Uint8Array) ||
    !Number.isInteger(width) ||
    !Number.isInteger(height) ||
    width < 16 ||
    width > 320 ||
    height < 16 ||
    height > 320 ||
    luma.length !== width * height
  ) {
    return false;
  }
  const api = await loadUtilityInstance();
  const inputPtr = api.qr_input();
  try {
    new Uint8Array(api.memory.buffer, inputPtr, luma.length).set(luma);
    return api.probe_totp_qr(width, height) === 1;
  } finally {
    new Uint8Array(api.memory.buffer, inputPtr, luma.length).fill(0);
  }
}

export async function isNonSubmitAction(label) {
  if (typeof label !== 'string' || !label.trim()) return false;
  const api = await loadUtilityInstance();
  if (typeof api.is_non_submit_action !== 'function') {
    throw new Error('WASM module missing is_non_submit_action export; rebuild noise.wasm');
  }
  const bytes = truncateUtf8(label, 512);
  if (bytes.length === 0) return false;
  const inputPtr = api.noise_input();
  try {
    new Uint8Array(api.memory.buffer, inputPtr, bytes.length).set(bytes);
    return api.is_non_submit_action(bytes.length) === 1;
  } finally {
    new Uint8Array(api.memory.buffer, inputPtr, bytes.length).fill(0);
  }
}

export async function pickHiddenCaptureUsername(fields) {
  if (!Array.isArray(fields) || fields.length === 0) return null;
  const api = await loadUtilityInstance();
  const config = cachedConfig ?? readProtocolConfigFromApi(api);
  const maxPacket = config.MAX_NOISE_BYTES;
  const limited = fields.slice(0, MAX_WEB_FIELDS);

  const encoder = createFrameEncoder();
  encoder.pushU16(limited.length);
  for (const field of limited) encoder.pushField(field);
  const total = encoder.total;
  if (total > maxPacket) return null;

  const inputPtr = api.noise_input();
  const outputPtr = api.noise_output();
  let outLen = -1;
  try {
    encoder.writeTo(api.memory, inputPtr);
    if (typeof api.pick_hidden_capture_username !== 'function') {
      throw new Error('WASM module missing pick_hidden_capture_username export; rebuild noise.wasm');
    }
    outLen = api.pick_hidden_capture_username(total);
    if (outLen <= 0) return null;
    const parsed = JSON.parse(decodeUtf8.decode(new Uint8Array(api.memory.buffer, outputPtr, outLen)));
    return Number.isInteger(parsed?.index) ? parsed.index : null;
  } finally {
    new Uint8Array(api.memory.buffer, inputPtr, total).fill(0);
    new Uint8Array(api.memory.buffer, outputPtr, outLen > 0 ? outLen : 0).fill(0);
  }
}

export function registrableDomainSync(host) {
  if (!loadedUtilityApi || typeof host !== 'string' || !host) return null;
  if (typeof loadedUtilityApi.registrable_domain !== 'function') return null;
  const bytes = truncateUtf8(host, 512);
  if (bytes.length === 0) return null;
  const inputPtr = loadedUtilityApi.noise_input();
  const outputPtr = loadedUtilityApi.noise_output();
  let outLen = -1;
  try {
    new Uint8Array(loadedUtilityApi.memory.buffer, inputPtr, bytes.length).set(bytes);
    outLen = loadedUtilityApi.registrable_domain(bytes.length);
    if (outLen <= 0) return null;
    return decodeUtf8.decode(new Uint8Array(loadedUtilityApi.memory.buffer, outputPtr, outLen));
  } finally {
    new Uint8Array(loadedUtilityApi.memory.buffer, inputPtr, bytes.length).fill(0);
    new Uint8Array(loadedUtilityApi.memory.buffer, outputPtr, outLen > 0 ? outLen : 0).fill(0);
  }
}

export async function registrableDomain(host) {
  if (typeof host !== 'string' || !host) return null;
  await loadUtilityInstance();
  return registrableDomainSync(host);
}

export async function computeClientFingerprint(privateKey) {
  if (!(privateKey instanceof Uint8Array) || privateKey.length !== 32) {
    throw new TypeError('Fingerprint requires a 32-byte private key');
  }
  const api = await loadUtilityInstance();
  if (typeof api.client_fingerprint !== 'function') {
    throw new Error('WASM module missing client_fingerprint export; rebuild noise.wasm');
  }
  const inputPtr = api.noise_input();
  const outputPtr = api.noise_output();
  let outLen = -1;
  try {
    new Uint8Array(api.memory.buffer, inputPtr, 32).set(privateKey);
    outLen = api.client_fingerprint(32);
    if (outLen <= 0) throw new Error('Client fingerprint unavailable');
    return decodeUtf8.decode(new Uint8Array(api.memory.buffer, outputPtr, outLen));
  } finally {
    new Uint8Array(api.memory.buffer, inputPtr, 32).fill(0);
    new Uint8Array(api.memory.buffer, outputPtr, outLen > 0 ? outLen : 0).fill(0);
  }
}

// Each connection owns its Wasm memory, handshake transcript and transport nonces.
export async function openNoise(privateKey) {
  if (!(privateKey instanceof Uint8Array) || privateKey.length !== 32) {
    throw new TypeError('Noise requires a 32-byte private key');
  }
  let api = await instantiateModule();
  const config = cachedConfig ?? readProtocolConfigFromApi(api);
  const maxNoiseBytes = config.MAX_NOISE_BYTES;
  const input = api.noise_input();
  const output = api.noise_output();

  function call(operation, bytes = empty) {
    if (!api) throw new Error('Noise connection closed');
    if (!(bytes instanceof Uint8Array) || bytes.length > maxNoiseBytes) {
      throw new RangeError('Invalid Noise packet');
    }
    const memory = api.memory;
    let length = -1;
    try {
      new Uint8Array(memory.buffer, input, bytes.length).set(bytes);
      length = api[operation](bytes.length);
      if (length < 0) throw new Error('Noise operation failed');
      return new Uint8Array(memory.buffer, output, length).slice();
    } catch (error) {
      api = null;
      throw error;
    } finally {
      // The allocator may grow memory during the call. Recreate views after it returns.
      new Uint8Array(memory.buffer, input, bytes.length).fill(0);
      new Uint8Array(memory.buffer, output, length < 0 ? maxNoiseBytes : length).fill(0);
    }
  }

  call('noise_open', privateKey);
  return {
    write(bytes) { return call('noise_write', bytes); },
    read(bytes) { return call('noise_read', bytes); },
    peer() { return call('noise_peer'); },
    finish() {
      const result = call('noise_finish');
      return { remote: result.slice(0, 32), hash: result.slice(32) };
    },
  };
}
