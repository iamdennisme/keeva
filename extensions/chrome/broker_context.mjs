import { encodeBase64Url } from './crypto/codec.mjs';

export function origin(url) {
  try {
    const parsed = new URL(url);
    return ['https:', 'http:'].includes(parsed.protocol) ? parsed.origin : null;
  } catch {
    return null;
  }
}

export function framePath(url) {
  try {
    const parsed = new URL(url);
    if (!['https:', 'http:'].includes(parsed.protocol)) return null;
    const path = parsed.pathname || '/';
    if (
      !path.startsWith('/') ||
      path.includes('?') ||
      path.includes('#') ||
      /[\x00-\x1f\x7f]/.test(path) ||
      new TextEncoder().encode(path).length > 1024
    ) {
      return null;
    }
    return path;
  } catch {
    return null;
  }
}

export function requestId() {
  return encodeBase64Url(crypto.getRandomValues(new Uint8Array(16)));
}

export const cancelled = () => ({ status: 'cancelled' });
export const sameContext = (a, b) => b && Object.keys(a).every((key) => a[key] === b[key]);

export function isFirefoxRuntime(browser) {
  try {
    return Boolean(browser?.runtime?.getURL?.('')?.startsWith('moz-extension://'));
  } catch {
    return false;
  }
}

export function syntheticDocumentId(tabId, frameId, frameOrigin) {
  return `ff:${tabId}:${frameId}:${frameOrigin}`;
}

export function frameTargetOptions(browser, target) {
  if (isFirefoxRuntime(browser)) {
    return { frameId: target.frameId };
  }
  return { documentId: target.documentId };
}

export function isFrameActive(browser, frame) {
  if (!frame) return false;
  if (isFirefoxRuntime(browser) && frame.documentLifecycle === undefined) {
    return typeof frame.url === 'string' && /^https?:\/\//.test(frame.url);
  }
  return frame.documentLifecycle === 'active';
}

export function connectionView(state, pair) {
  if (state.status === 'pairing') {
    return pair && state.pairingId
      ? { status: 'pairing', pairingId: state.pairingId }
      : { status: 'unpaired' };
  }
  return { status: state.status };
}

export async function cancelPairing(channel, pairingId) {
  try {
    await channel.cancelPairing({ pairingId });
  } catch {
    // Native approval may have finished before this click reached the worker.
    const state = channel.state;
    if (state.status === 'ready') return { status: 'paired' };
    if (pairingId && state.status === 'pairing' && state.pairingId === pairingId) return state;
  }
  return cancelled();
}

export async function resolveSenderContextDetailed(browser, sender, signal) {
  const tabId = sender.tab?.id;
  const { frameId } = sender;
  const firefox = isFirefoxRuntime(browser);
  const rawDocumentId = sender.documentId;
  if (
    sender.id !== browser.runtime.id ||
    !Number.isInteger(tabId) ||
    !Number.isInteger(frameId) ||
    (!firefox && !rawDocumentId)
  )
    return { context: null, reason: 'cancelled' };
  if (signal?.aborted) return { context: null, reason: 'cancelled' };
  const frameFor = (id) => browser.webNavigation.getFrame({ tabId, frameId: id });
  const [tab, top, frame] = await Promise.all([
    browser.tabs.get(tabId),
    frameFor(0),
    frameFor(frameId),
  ]);
  if (signal?.aborted) return { context: null, reason: 'cancelled' };
  const frameOrigin = origin(frame?.url);
  const topOrigin = origin(top?.url);
  const senderUrlOrigin = origin(sender.url);
  const senderOrigin = sender.origin ?? (firefox ? senderUrlOrigin : undefined);
  const documentId =
    rawDocumentId || (firefox && frameOrigin ? syntheticDocumentId(tabId, frameId, frameOrigin) : '');
  const frameDocumentId =
    frame?.documentId || (firefox && frameOrigin ? syntheticDocumentId(tabId, frameId, frameOrigin) : '');
  const topDocumentId =
    top?.documentId || (firefox && topOrigin ? syntheticDocumentId(tabId, 0, topOrigin) : '');
  if (
    !tab.active ||
    !topOrigin ||
    !frameOrigin ||
    frameOrigin !== senderOrigin ||
    senderUrlOrigin !== frameOrigin ||
    !documentId ||
    frameDocumentId !== documentId ||
    !topDocumentId ||
    !isFrameActive(browser, frame) ||
    !isFrameActive(browser, top)
  )
    return { context: null, reason: 'cancelled' };
  if (frameId !== 0) {
    let proof;
    let attestFailed = false;
    try {
      proof = await browser.tabs.sendMessage(
        tabId,
        { action: 'document', op: 'attest' },
        frameTargetOptions(browser, { frameId: 0, documentId: topDocumentId }),
      );
    } catch {
      attestFailed = true;
    }
    if (signal?.aborted) return { context: null, reason: 'cancelled' };
    if (attestFailed) {
      const currentTop = await frameFor(0).catch(() => null);
      const stillActive =
        !signal?.aborted &&
        ((firefox && !currentTop?.documentId) || currentTop?.documentId === topDocumentId) &&
        isFrameActive(browser, currentTop) &&
        origin(currentTop.url) === topOrigin;
      return { context: null, reason: stillActive ? 'reloadRequired' : 'cancelled' };
    }
    const proofOrigin = proof?.origin ?? (firefox ? origin(proof?.url) : undefined);
    const proofDocumentId =
      proof?.documentId || (firefox && proofOrigin ? syntheticDocumentId(tabId, 0, proofOrigin) : '');
    if (
      !proof ||
      proofOrigin === 'null' ||
      proofOrigin !== topOrigin ||
      proofDocumentId !== topDocumentId ||
      (proof.frameId !== undefined && proof.frameId !== 0)
    )
      return { context: null, reason: 'cancelled' };
  }
  const path = framePath(frame?.url);
  return {
    context: {
      tabId,
      frameId,
      topDocumentId,
      documentId,
      frameOrigin,
      topOrigin,
      ...(path ? { framePath: path } : {}),
    },
    reason: null,
  };
}

export async function resolveSenderContext(browser, sender, signal) {
  return (await resolveSenderContextDetailed(browser, sender, signal)).context;
}
