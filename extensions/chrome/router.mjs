import { cancelPairing, connectionView } from './broker.mjs';
import {
  cancelled,
  frameTargetOptions,
  isFirefoxRuntime,
  isFrameActive,
  origin,
  syntheticDocumentId,
} from './broker_context.mjs';
import { decodeBase64 } from './crypto/codec.mjs';
import {
  inspectWebCaptureForm as wasmInspectWebCaptureForm,
  inspectWebForms as wasmInspectWebForms,
  probeTotpQr as wasmProbeTotpQr,
} from './crypto/noise.mjs';
import { ensureProtocolConfig, protocolConfig } from './protocol.mjs';

const MAX_PROBE_EDGE = 320;
const MAX_PROBE_BASE64_CHARS = Math.ceil(MAX_PROBE_EDGE * MAX_PROBE_EDGE * 4 / 3) + 4;
const MAX_CLASSIFY_GROUPS = 64;

export function createRouter(
  browser,
  broker,
  channel,
  readAppearance,
  {
    probeTotpQr,
    inspectWebForms,
    inspectWebCaptureForm,
    ensureProtocolConfig: ensureConfig = ensureProtocolConfig,
  } = {},
) {
  const popups = new Map();
  const focused = new Map();
  const scans = new Map();
  async function probeQr(luma, width, height) {
    if (probeTotpQr) return probeTotpQr(luma, width, height);
    return wasmProbeTotpQr(luma, width, height);
  }
  async function classifyForms(payload) {
    if (inspectWebForms) return inspectWebForms(payload);
    return wasmInspectWebForms(payload);
  }
  async function classifyCaptureForm(group) {
    if (inspectWebCaptureForm) return inspectWebCaptureForm(group);
    return wasmInspectWebCaptureForm(group);
  }
  const activeTab = async () => (await browser.tabs.query({ active: true, lastFocusedWindow: true }))[0]?.id;
  const deliver = (target, command) =>
    browser.tabs.sendMessage(
      target.tabId,
      { action: 'document', ...command },
      frameTargetOptions(browser, target),
    );

  function frameDocId(tabId, frame) {
    if (frame.documentId) return frame.documentId;
    const frameOrigin = origin(frame.url);
    return isFirefoxRuntime(browser) && frameOrigin
      ? syntheticDocumentId(tabId, frame.frameId, frameOrigin)
      : frame.documentId;
  }

  async function activePageOrigin(tabId) {
    if (!Number.isInteger(tabId)) return null;
    const frames = await browser.webNavigation?.getAllFrames?.({ tabId });
    const top = frames?.find((frame) => frame.frameId === 0 && isFrameActive(browser, frame));
    return origin(top?.url);
  }

  async function chooseTarget(tabId) {
    if (!Number.isInteger(tabId)) return { target: null, classifierFailed: false };
    const frames = ((await browser.webNavigation.getAllFrames({ tabId })) || []).filter(
      (frame) => isFrameActive(browser, frame) && /^https?:\/\//.test(frame.url),
    );
    const preferred = focused.get(tabId);
    // A blurred action popup can still refer to the last field the user focused.
    const options = [
      frames.find((frame) => frameDocId(tabId, frame) === preferred),
      frames.find((frame) => frame.frameId === 0),
    ].filter(Boolean);
    let classifierFailed = false;
    async function describe(frame) {
      const target = { tabId, frameId: frame.frameId, documentId: frameDocId(tabId, frame) };
      const info = await deliver(target, { op: 'describe' }).catch(() => null);
      if (info?.classifierFailed) classifierFailed = true;
      return info?.supported ? { target, focused: info.focused } : null;
    }
    const preferredFrames = new Set(options);
    for (const frame of preferredFrames) {
      const match = await describe(frame);
      if (match) return { target: match.target, classifierFailed: false };
    }
    const remaining = frames.filter(frame => !preferredFrames.has(frame));
    const matches = await Promise.all(remaining.map(describe));
    const picked = (matches.find(match => match?.focused) || matches.find(Boolean))?.target ?? null;
    return { target: picked, classifierFailed: !picked && classifierFailed };
  }

  async function chooseWebTotp(tabId, signal) {
    if (!Number.isInteger(tabId)) return null;
    const frames = ((await browser.webNavigation.getAllFrames({ tabId })) || []).filter(
      (frame) => isFrameActive(browser, frame) && /^https?:\/\//.test(frame.url),
    );
    if (signal?.aborted) return null;
    const top = frames.find(frame => frame.frameId === 0);
    if (!top) return null;
    const targetFor = (frame) => ({
      tabId,
      frameId: frame.frameId,
      documentId: frameDocId(tabId, frame),
    });
    const described = await Promise.all(frames.map(async frame => {
      if (signal?.aborted) return { frame, info: null };
      const info = await deliver(targetFor(frame), { op: 'describe' }).catch(() => null);
      return { frame, info: signal?.aborted ? null : info };
    }));
    if (signal?.aborted) return null;
    const preferred = described.find(
      ({ frame, info }) => frameDocId(tabId, frame) === focused.get(tabId) && info?.hasTotp === true,
    );
    const topTotp = described.find(({ frame, info }) => frame.frameId === 0 && info?.hasTotp === true);
    const children = described.filter(({ frame, info }) => frame.frameId !== 0 && info?.hasTotp === true);
    const uniqueChild = children.length === 1 && new URL(children[0].frame.url).origin === new URL(top.url).origin
      ? children[0].frame : null;
    return targetFor(preferred?.frame || topTotp?.frame || uniqueChild || top);
  }

  async function scanTotp(tabId, contextKey = 'shortcut') {
    await ensureProtocolConfig();
    if (scans.has(contextKey) || broker.webTotp) return { status: 'webTotpError', code: 'busy' };
    const attempt = { controller: new AbortController(), tabId };
    scans.set(contextKey, attempt);
    const { signal } = attempt.controller;
    try {
      if (tabId === undefined) tabId = await activeTab();
      if (signal.aborted) return cancelled();
      attempt.tabId = tabId;
      const target = await chooseWebTotp(tabId, signal).catch(() => null);
      if (signal.aborted) return cancelled();
      if (!target) return { status: 'webTotpError', code: 'unsupported' };
      const view = await broker.beginWebTotp(target, contextKey, { signal });
      return signal.aborted ? cancelled() : view;
    } finally {
      if (scans.get(contextKey) === attempt) scans.delete(contextKey);
    }
  }

  function abortScan(contextKey, attempt = scans.get(contextKey)) {
    if (!attempt) return;
    attempt.controller.abort();
    if (scans.get(contextKey) === attempt) scans.delete(contextKey);
  }

  async function handlePopup(msg) {
    if (msg.op === 'cancelPairing') return cancelPairing(channel, msg.pairingId);
    if (msg.op === 'webTotpCancel') {
      abortScan(msg.contextKey);
      return broker.cancelWebTotp(msg.contextKey);
    }
    if (msg.op === 'webTotpUnlock') {
      return broker.unlockWebTotp(msg.contextKey, { openWindow: msg.openWindow === true });
    }
    if (msg.op === 'webTotpBegin') return scanTotp(undefined, msg.contextKey);
    const key = msg.contextKey;
    if (msg.op === 'open') {
      const activeWebTotp = broker.activeWebTotpView?.(key);
      if (activeWebTotp) {
        popups.delete(key);
        return {
          ...activeWebTotp,
          appearance: await readAppearance(),
          webTotpErrors: protocolConfig().WEB_TOTP_ERRORS,
        };
      }
    }
    const tabId = await activeTab();
    let target = popups.get(key);
    const pair = msg.op === 'open' || (msg.op === 'retry' && msg.pair === true);
    const resetHost = msg.op === 'retry' && msg.pair === true && msg.resetHost === true;
    const launch = msg.op === 'retry' && msg.launch === true;
    const opening = msg.op === 'open' || (!target && msg.op === 'retry');
    if (opening) {
      if (target) popups.delete(key);
      const picked = await chooseTarget(tabId).catch(() => ({ target: null, classifierFailed: false }));
      target = picked.target;
      if (!target) {
        const pageOrigin = await activePageOrigin(tabId).catch(() => null);
        const state = await channel.connect({ pair, ...(resetHost ? { resetHost: true } : {}),
          ...(launch ? { launch: true } : {}) });
        const view = state.status === 'ready'
          ? {
              status: picked.classifierFailed ? 'classifierUnavailable' : 'unsupported',
              canWebTotp: Boolean(pageOrigin),
            }
          : connectionView(state, pair);
        return {
          ...view,
          ...(pageOrigin ? { origin: pageOrigin } : {}),
          appearance: await readAppearance(),
          webTotpErrors: protocolConfig().WEB_TOTP_ERRORS,
        };
      }
      for (const [oldKey, old] of popups) if (old.tabId === tabId) popups.delete(oldKey);
      popups.set(key, target);
    }
    if (
      !target ||
      target.tabId !== tabId ||
      !['open', 'retry', 'query', 'release', 'unlock', 'close'].includes(msg.op)
    )
      return cancelled();
    if (msg.op === 'close') popups.delete(key);
    const reply = await deliver(target, {
      op: 'popup',
      command: msg.op,
      opening,
      pair,
      resetHost,
      launch,
      contextKey: key,
      intent: msg.intent,
      search: msg.search,
      entryToken: msg.entryToken,
      confirmationToken: msg.confirmationToken,
      ...(msg.op === 'unlock' && msg.openWindow === true ? { openWindow: true } : {}),
    });
    if (reply && reply.appearance === undefined) {
      return {
        ...reply,
        appearance: await readAppearance(),
        ...(msg.op === 'open' ? { webTotpErrors: protocolConfig().WEB_TOTP_ERRORS } : {}),
      };
    }
    return msg.op === 'open' && reply ? { ...reply, webTotpErrors: protocolConfig().WEB_TOTP_ERRORS } : reply;
  }

  async function handleProbeQr(msg) {
    const { width, height, luma } = msg;
    if (
      !Number.isInteger(width) ||
      !Number.isInteger(height) ||
      width < 16 ||
      width > MAX_PROBE_EDGE ||
      height < 16 ||
      height > MAX_PROBE_EDGE ||
      typeof luma !== 'string' ||
      !luma ||
      luma.length > MAX_PROBE_BASE64_CHARS
    ) {
      return { isTotp: false };
    }
    let bytes;
    try {
      bytes = decodeBase64(luma);
      if (bytes.length !== width * height) return { isTotp: false };
      return { isTotp: Boolean(await probeQr(bytes, width, height)) };
    } catch {
      return { isTotp: false };
    } finally {
      bytes?.fill(0);
    }
  }

  async function handleClassifyForms(msg) {
    if (!Array.isArray(msg.groups) || msg.groups.length > MAX_CLASSIFY_GROUPS) {
      return { groups: [], fallback: null };
    }
    const fallbackField = msg.fallbackField && typeof msg.fallbackField === 'object' ? msg.fallbackField : null;
    try {
      return await classifyForms({ groups: msg.groups, fallbackField });
    } catch {
      return cancelled();
    }
  }

  async function handleClassifyCaptureForm(msg) {
    if (!msg.group || typeof msg.group !== 'object') {
      return { kind: 'none', username: null, currentPassword: null, newPassword: null, confirmPassword: null };
    }
    try {
      return await classifyCaptureForm(msg.group);
    } catch {
      return { kind: 'none', username: null, currentPassword: null, newPassword: null, confirmPassword: null };
    }
  }

  async function handleWebCredential(msg, sender) {
    if (msg.op === 'stageUsername') return broker.stageWebCredentialUsername(sender, msg);
    if (msg.op === 'capture') return broker.captureWebCredential(sender, msg);
    if (msg.op === 'offer') return broker.offerWebCredential(sender, msg);
    if (msg.op === 'queryOffer' || msg.op === 'ready') return broker.queryWebCredentialOffer(sender);
    if (msg.op === 'begin') return broker.beginWebCredential(sender, msg.offerId);
    if (msg.op === 'commit') return broker.commitWebCredential(sender, msg);
    if (msg.op === 'unlock') {
      return broker.unlockWebCredential(sender, msg.offerId, { openWindow: msg.openWindow === true });
    }
    if (msg.op === 'cancel') return broker.cancelWebCredential(sender, msg.offerId);
    if (msg.op === 'dismiss') return broker.dismissWebCredential(sender, msg.offerId);
    return cancelled();
  }

  async function handleWebTotpElement(msg, sender) {
    if (typeof msg.contextKey !== 'string' || !msg.contextKey || msg.contextKey.length > 128) {
      return cancelled();
    }
    if (msg.op === 'begin') {
      if (typeof msg.imageDataUrl !== 'string') return cancelled();
      return broker.beginWebTotpElement(sender, msg.contextKey, msg.imageDataUrl);
    }
    if (msg.op === 'unlock') {
      return broker.unlockWebTotp(msg.contextKey, { openWindow: msg.openWindow === true });
    }
    if (msg.op === 'cancel') return broker.cancelWebTotp(msg.contextKey);
    return cancelled();
  }

  function isValidPopupSender(msg, sender) {
    return (
      msg.action === 'popup' &&
      !sender.tab &&
      sender.url === browser.runtime.getURL('popup.html') &&
      typeof msg.contextKey === 'string' &&
      Boolean(msg.contextKey) &&
      msg.contextKey.length <= 128
    );
  }

  async function message(msg, sender) {
    if (!msg || sender.id !== browser.runtime.id) return cancelled();
    try {
      await ensureConfig();
    } catch {
      if (msg.action === 'appearance') {
        return { appearance: await readAppearance().catch(() => undefined) };
      }
      if (isValidPopupSender(msg, sender) && (msg.op === 'open' || msg.op === 'retry')) {
        const tabId = await activeTab().catch(() => null);
        const pageOrigin = await activePageOrigin(tabId).catch(() => null);
        return {
          status: 'classifierUnavailable',
          canWebTotp: false,
          ...(pageOrigin ? { origin: pageOrigin } : {}),
          appearance: await readAppearance().catch(() => undefined),
        };
      }
      if (msg.action === 'probeQr' && sender.tab) return { isTotp: false };
      return cancelled();
    }
    if (msg.action === 'appearance') {
      return {
        appearance: await readAppearance(),
        webTotpErrors: protocolConfig().WEB_TOTP_ERRORS,
        webCredentialErrors: protocolConfig().WEB_CREDENTIAL_ERRORS,
      };
    }
    if (
      msg.action === 'clientId' &&
      (sender.tab || sender.url === browser.runtime.getURL('popup.html'))
    ) {
      const clientId = await channel.getClientId?.().catch(() => null);
      return { clientId: typeof clientId === 'string' ? clientId : null };
    }
    if (msg.action === 'classifyForms' && sender.tab) return handleClassifyForms(msg);
    if (msg.action === 'classifyCaptureForm' && sender.tab) return handleClassifyCaptureForm(msg);
    if (msg.action === 'webCredential' && sender.tab) return handleWebCredential(msg, sender);
    if (msg.action === 'webCredentialReady' && sender.tab) {
      return broker.queryWebCredentialOffer(sender, { push: true });
    }
    if (msg.action === 'focus') {
      const context = await broker.context(sender);
      if (context) focused.set(context.tabId, context.documentId);
      return {};
    }
    if (msg.action === 'identity' && sender.tab) {
      const firefox = isFirefoxRuntime(browser);
      const senderOrigin = sender.origin ?? (firefox ? origin(sender.url) : sender.origin);
      const documentId =
        sender.documentId ||
        (firefox && senderOrigin
          ? syntheticDocumentId(sender.tab.id, sender.frameId, senderOrigin)
          : sender.documentId);
      return {
        origin: senderOrigin,
        url: sender.url,
        documentId,
        frameId: sender.frameId,
      };
    }
    if (msg.action === 'probeQr' && sender.tab) return handleProbeQr(msg);
    if (msg.action === 'webTotpElement' && sender.tab) return handleWebTotpElement(msg, sender);
    if (msg.action === 'field') return broker.handle(sender, msg);
    if (!isValidPopupSender(msg, sender)) return cancelled();
    return handlePopup(msg);
  }

  function navigate(tabId, frameId, url) {
    for (const [key, attempt] of scans) {
      if (attempt.tabId === undefined || attempt.tabId === tabId) abortScan(key, attempt);
    }
    broker.navigate(tabId, frameId, url);
    if (frameId === 0) focused.delete(tabId);
    for (const [key, target] of popups) {
      if (target.tabId === tabId && (!frameId || frameId === target.frameId)) popups.delete(key);
    }
  }

  return {
    connect: port => broker.attachPasskey(port),
    message,
    navigate,
    scanTotp,
    async shortcut(tabId) {
      const { target } = await chooseTarget(tabId ?? (await activeTab()));
      if (target) await deliver(target, { op: 'shortcut' });
    },
  };
}
