import { readFile } from 'node:fs/promises';
import { ensureProtocolConfig, protocolConfig } from '../../protocol.mjs';
import { inspectWebForms } from '../../crypto/noise.mjs';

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
