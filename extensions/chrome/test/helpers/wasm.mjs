import { readFile } from 'node:fs/promises';
import { ensureProtocolConfig, protocolConfig } from '../../protocol.mjs';
import {
  inspectWebCaptureForm,
  inspectWebForms,
  isNonSubmitAction,
  pickHiddenCaptureUsername,
  registrableDomain,
} from '../../crypto/noise.mjs';

export const wasmUrl = new URL('../../crypto/noise.wasm', import.meta.url);

export function installWasmFetch() {
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (url, ...rest) => {
    if (String(url) === wasmUrl.href) {
      return new Response(await readFile(wasmUrl), {
        headers: { 'Content-Type': 'application/wasm' },
      });
    }
    return originalFetch(url, ...rest);
  };
  return () => {
    globalThis.fetch = originalFetch;
  };
}

export async function initTestProtocol() {
  const restore = installWasmFetch();
  try {
    await ensureProtocolConfig();
    return protocolConfig();
  } finally {
    restore();
  }
}

export async function inspectFormsWithWasm(payload) {
  const restore = installWasmFetch();
  try {
    await ensureProtocolConfig();
    return await inspectWebForms(payload);
  } finally {
    restore();
  }
}

export async function inspectCaptureFormWithWasm(group) {
  const restore = installWasmFetch();
  try {
    await ensureProtocolConfig();
    return await inspectWebCaptureForm(group);
  } finally {
    restore();
  }
}

export async function isNonSubmitActionWithWasm(label) {
  const restore = installWasmFetch();
  try {
    await ensureProtocolConfig();
    return await isNonSubmitAction(label);
  } finally {
    restore();
  }
}

export async function pickHiddenCaptureUsernameWithWasm(fields) {
  const restore = installWasmFetch();
  try {
    await ensureProtocolConfig();
    return await pickHiddenCaptureUsername(fields);
  } finally {
    restore();
  }
}

export async function registrableDomainWithWasm(host) {
  const restore = installWasmFetch();
  try {
    await ensureProtocolConfig();
    return await registrableDomain(host);
  } finally {
    restore();
  }
}
