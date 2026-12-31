import { requestId, resolveSenderContext, sameContext } from './broker_context.mjs';
import {
  ensureProtocolConfig,
  protocolConfig,
  resolvePasskeyErrorDisposition,
} from './protocol.mjs';

const utf8 = new TextEncoder();
const validMessage = (message, maxRequestBytes) => {
  if (!message || typeof message !== 'object' || Array.isArray(message)) return false;
  const required = message.op === 'begin' ? ['op', 'kind', 'requestJson']
    : message.op === 'sign' ? ['op', 'entryToken']
      : ['unlock', 'createConfirm', 'cancel'].includes(message.op) ? ['op'] : [];
  const optional = message.op === 'unlock' ? ['openWindow'] : [];
  const keys = Object.keys(message);
  return required.length > 0 &&
    required.every(key => Object.hasOwn(message, key)) &&
    keys.every(key => required.includes(key) || optional.includes(key)) &&
    (!Object.hasOwn(message, 'openWindow') || typeof message.openWindow === 'boolean') &&
    (message.op !== 'begin' || (['assert', 'create'].includes(message.kind) &&
      typeof message.requestJson === 'string' &&
      message.requestJson.length > 0 &&
      utf8.encode(message.requestJson).length <= maxRequestBytes)) &&
    (message.op !== 'sign' || typeof message.entryToken === 'string');
};
const topContext = context => context?.frameId === 0 &&
  context.documentId === context.topDocumentId && context.frameOrigin === context.topOrigin &&
  (() => { try { const url = new URL(context.frameOrigin);
    return url.protocol === 'https:' || (url.protocol === 'http:' && url.hostname === 'localhost');
  } catch { return false; } })();

export class PasskeyBroker {
  constructor(browser, channel, { resolveContext, makeRequestId = requestId, onCreated } = {}) {
    this.browser = browser;
    this.channel = channel;
    this.resolveContext = resolveContext ?? ((sender, signal) => resolveSenderContext(browser, sender, signal));
    this.makeRequestId = makeRequestId;
    this.onCreated = onCreated;
    this.flows = new Map();
  }

  attach(port) {
    if (port.name !== 'keeva-passkey' || port.sender?.id !== this.browser.runtime.id || !port.sender?.tab) return false;
    port.onMessage.addListener(message => {
      void this.handle(port, message).catch(() => this.cancel(port, 'unavailable'));
    });
    port.onDisconnect.addListener(() => this.cancel(port, 'cancelled', false));
    return true;
  }

  emit(port, view) {
    try { port.postMessage({ action: 'passkeyStatus', view }); }
    catch { this.cancel(port, 'cancelled', false); }
  }

  drop(flow, cancelNative) {
    if (this.flows.get(flow.port) !== flow) return;
    this.flows.delete(flow.port);
    clearTimeout(flow.timer);
    flow.controller.abort();
    flow.tokens.clear();
    if (cancelNative) {
      try { this.channel.cancel(flow.id)?.catch?.(() => {}); } catch { /* Connection ended. */ }
    }
  }

  errorDisposition(flow, code) {
    const base = resolvePasskeyErrorDisposition(code);
    if (flow?.engaged && base.disposition === 'fallback') {
      return { disposition: 'reject', exception: 'NotAllowedError' };
    }
    return base;
  }

  cancel(port, code = 'cancelled', notify = true) {
    const flow = this.flows.get(port);
    if (flow) this.drop(flow, true);
    if (notify) this.emit(port, { status: 'error', code, ...this.errorDisposition(flow, code) });
  }

  invalidate(preserveRequestId) {
    for (const flow of this.flows.values()) {
      if (flow.id !== preserveRequestId) this.cancel(flow.port);
    }
  }

  navigate(tabId, frameId) {
    for (const flow of this.flows.values()) {
      if (flow.sender.tab.id === tabId && (frameId === 0 || frameId === flow.sender.frameId)) this.cancel(flow.port);
    }
  }

  async current(flow) {
    if (this.flows.get(flow.port) !== flow || flow.controller.signal.aborted) return false;
    const context = await this.resolveContext(flow.sender, flow.controller.signal).catch(() => null);
    const live = this.flows.get(flow.port) === flow && !flow.controller.signal.aborted;
    if (!live) return false;
    if (!topContext(context) || (flow.context && !sameContext(flow.context, context))) {
      this.cancel(flow.port, 'invalidOrigin');
      return false;
    }
    flow.context ??= context;
    return true;
  }

  async handle(port, message) {
    const { REQUEST_LIFETIME_MS, PASSKEY_POLICY } = await ensureProtocolConfig();
    if (!validMessage(message, PASSKEY_POLICY.maxRequestBytes)) { this.cancel(port, 'invalidRequest'); return; }
    if (message.op === 'cancel') { this.cancel(port); return; }
    if (message.op === 'begin') {
      if (this.flows.has(port) || this.flows.size >= 8) {
        this.emit(port, { status: 'error', code: 'busy', ...resolvePasskeyErrorDisposition('busy') });
        return;
      }
      const flow = { port, sender: port.sender, id: this.makeRequestId(), create: message.kind === 'create',
        stage: 'begin', engaged: false, busy: true, tokens: new Set(), controller: new AbortController() };
      this.flows.set(port, flow);
      flow.timer = setTimeout(() => this.cancel(port, 'expired'), REQUEST_LIFETIME_MS);
      flow.timer.unref?.();
      if (!(await this.current(flow))) return;
      const state = await this.channel.connect();
      if (this.flows.get(port) !== flow) return;
      if (state.status !== 'ready') { this.cancel(port, 'unavailable'); return; }
      if (!(await this.current(flow))) return;
      const payload = { requestId: flow.id, context: flow.context, requestJson: message.requestJson };
      const reply = await (flow.create ? this.channel.passkeyCreateBegin(payload) : this.channel.passkeyAssertQuery(payload));
      await this.consume(flow, reply);
      return;
    }
    const flow = this.flows.get(port);
    if (!flow || flow.busy || (message.op === 'sign' && (flow.stage !== 'candidates' || !flow.tokens.has(message.entryToken))) ||
        (message.op === 'unlock' && flow.stage !== 'locked') ||
        (message.op === 'createConfirm' && (!flow.create || flow.stage !== 'createReady'))) {
      this.emit(port, { status: 'error', code: 'invalidToken', ...resolvePasskeyErrorDisposition('invalidToken') });
      return;
    }
    flow.busy = true;
    if (message.op === 'createConfirm') flow.inlineCreated = true;
    if (!(await this.current(flow))) return;
    if (message.op === 'unlock') {
      await this.channel.allowForeground?.();
      if (!(await this.current(flow))) return;
    }
    const payload = { requestId: flow.id, context: flow.context };
    const reply = await (message.op === 'sign'
      ? this.channel.passkeyAssertSign({ ...payload, entryToken: message.entryToken })
      : message.op === 'createConfirm'
        ? this.channel.passkeyCreateConfirm(payload)
        : this.channel.passkeyUnlock({
            ...payload,
            ...(message.openWindow === true ? { openWindow: true } : {}),
          }));
    await this.consume(flow, reply);
  }

  async consume(flow, reply, startWait = true) {
    if (!(await this.current(flow))) return;
    if (reply.requestId !== flow.id) { this.cancel(flow.port, 'unavailable'); return; }
    flow.busy = false;
    if (reply.type === 'locked') {
      flow.engaged = true;
      flow.stage = 'locked';
      this.emit(flow.port, { status: 'locked' });
    } else if (reply.type === 'passkeyCandidates' && !flow.create) {
      flow.engaged = true;
      flow.stage = 'candidates';
      flow.tokens = new Set(reply.items.map(item => item.entryToken));
      this.emit(flow.port, { status: reply.type, rpId: reply.rpId, origin: reply.origin, items: reply.items });
    } else if (reply.type === 'passkeyCreateReady' && flow.create) {
      flow.engaged = true;
      flow.stage = 'createReady';
      this.emit(flow.port, {
        status: reply.type,
        rpId: reply.rpId,
        origin: reply.origin,
        username: reply.username,
        ...(reply.userDisplayName ? { userDisplayName: reply.userDisplayName } : {}),
      });
    } else if (reply.type === 'passkeyCreatePending' && flow.create) {
      flow.engaged = true;
      flow.stage = 'createPending';
      this.emit(flow.port, { status: reply.type });
      if (startWait) void this.finish(flow).catch(() => {
        if (this.flows.get(flow.port) === flow) this.cancel(flow.port, 'unavailable');
      });
    } else if ((reply.type === 'passkeySigned' && !flow.create) || (reply.type === 'passkeyCreated' && flow.create)) {
      this.emit(flow.port, { status: reply.type, responseJson: reply.responseJson });
      if (reply.type === 'passkeyCreated' && flow.inlineCreated) {
        this.onCreated?.(flow.sender.tab.id);
      }
      this.drop(flow, false);
    } else if (reply.type === 'error') {
      this.emit(flow.port, { status: 'error', code: reply.code, ...this.errorDisposition(flow, reply.code) });
      this.drop(flow, false);
    } else this.cancel(flow.port, 'unavailable');
  }

  async finish(flow) {
    while (this.flows.get(flow.port) === flow) {
      const reply = await this.channel.awaitPasskey(flow.id);
      if (!(await this.current(flow))) return;
      if (
        reply.type === 'error' &&
        reply.requestId === flow.id &&
        protocolConfig().PASSKEY_POLICY.retryableCreateErrors.includes(reply.code)
      ) {
        this.emit(flow.port, { status: 'passkeyCreatePending', code: reply.code });
        continue;
      }
      await this.consume(flow, reply, false);
      return;
    }
  }
}
