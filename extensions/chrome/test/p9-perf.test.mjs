import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import { setImmediate as settle } from 'node:timers/promises';
import { probeTotpQr } from '../crypto/noise.mjs';
import { initTestProtocol, inspectFormsWithWasm, installWasmFetch } from './helpers/wasm.mjs';

await initTestProtocol();

test('P9 synthetic trace: 10,000 nodes + 1 login form + 32 non-QR images + 60 Hz CSS toggles', async (t) => {
  const restoreWasmFetch = installWasmFetch();
  t.after(restoreWasmFetch);
  const nodeCount = 10_000;
  const imageCount = 32;
  const styleToggleFrames = 300; // 5 s @ 60 Hz

  let mutationCallback;
  let observedOptions;
  let nextFrame;
  let classifyCalls = 0;
  let qrProbeCalls = 0;
  let qrPassBytes = 0;
  let maxQrPassBytes = 0;
  let totalQrBytes = 0;
  let wakeupsFromCss = 0;
  let treeWalkerScans = 0;
  let treeWalkerNodesVisited = 0;

  class El {
    constructor(tag) {
      this.tagName = tag.toUpperCase();
      this.style = {};
      this.dataset = {};
      this.children = [];
      this.listeners = {};
      this.isConnected = true;
      this.nodeType = 1;
    }
    append(...items) { this.children.push(...items); }
    setAttribute() {}
    getAttribute() { return null; }
    attachShadow() {
      this.shadow = new El('shadow');
      return this.shadow;
    }
    getBoundingClientRect() {
      return { left: 20, right: 148, top: 20, bottom: 148, width: 128, height: 128 };
    }
    matches() { return false; }
    closest() { return null; }
    querySelector() { return null; }
    contains() { return false; }
    checkVisibility() { return true; }
    addEventListener(type, fn) { this.listeners[type] = fn; }
    emit(type, opts = {}) { this.listeners[type]?.({ type, target: this, isTrusted: true, ...opts }); }
    getContext() {
      return {
        fillStyle: '',
        fillRect() {},
        drawImage() {},
        getImageData(_x, _y, w, h) {
          return { data: new Uint8ClampedArray(w * h * 4).fill(42) };
        },
      };
    }
  }

  class Input extends El {
    constructor(autocomplete, type) {
      super('input');
      this.autocomplete = autocomplete;
      this.type = type;
      this.form = null;
      this.value = '';
    }
  }

  const bulkNodes = Array.from({ length: nodeCount }, () => new El('div'));
  const user = new Input('username', 'text');
  const pass = new Input('current-password', 'password');
  const images = Array.from({ length: imageCount }, (_, i) => {
    const img = new El('img');
    img.complete = true;
    img.naturalWidth = 128;
    img.naturalHeight = 128;
    img.src = `https://cdn.example.test/non-qr-${i}.png`;
    return img;
  });

  const allNodes = [...bulkNodes, user, pass, ...images];
  const doc = new El('document');
  doc.documentElement = new El('html');
  doc.documentElement.append = (n) => { n.isConnected = true; };
  doc.createElement = (tag) => new El(tag);
  doc.createTreeWalker = (_root, whatToShow) => {
    if (whatToShow === 1) treeWalkerScans++;
    let index = 0;
    return {
      nextNode() {
        if (index >= allNodes.length) return null;
        treeWalkerNodesVisited++;
        return allNodes[index++];
      },
    };
  };
  doc.querySelectorAll = (selector) => {
    if (selector === 'input') return [user, pass];
    if (selector === 'img,canvas,svg') return images;
    return bulkNodes;
  };
  doc.hasFocus = () => true;

  const win = new El('window');
  const timers = [];
  const ctx = vm.createContext({
    document: doc,
    window: win,
    HTMLInputElement: Input,
    NodeFilter: { SHOW_ELEMENT: 1 },
    Event,
    crypto,
    btoa,
    Uint8Array,
    Uint8ClampedArray,
    location: new URL('https://perf.example.test/login'),
    origin: 'https://perf.example.test',
    innerWidth: 1280,
    innerHeight: 800,
    MutationObserver: class {
      constructor(cb) { mutationCallback = cb; }
      observe(_target, opts) { observedOptions = opts; }
    },
    setTimeout: (fn) => { const entry = { fn, cancelled: false }; timers.push(entry); return entry; },
    clearTimeout: (entry) => { if (entry) entry.cancelled = true; },
    requestAnimationFrame: (fn) => { nextFrame = fn; },
    chrome: {
      runtime: {
        id: 'perf-fixture',
        onMessage: { addListener() {} },
        sendMessage: async (m) => {
          if (m.action === 'classifyForms') {
            classifyCalls++;
            return await inspectFormsWithWasm(m);
          }
          if (m.action === 'probeQr') {
            qrProbeCalls++;
            qrPassBytes += m.luma.length;
            totalQrBytes += m.luma.length;
            const luma = new Uint8Array(Buffer.from(m.luma, 'base64'));
            const isTotp = await probeTotpQr(luma, m.width, m.height);
            return { isTotp };
          }
          return { appearance: {} };
        },
      },
    },
    KeevaUI: { applyAppearance() {}, mount() { return { show() {}, destroy() {} }; } },
  });

  for (const p of ['../ui_assets.g.js', '../forms.js', '../content_dom.js', '../qr_dom.js', '../content.js']) {
    vm.runInContext(readFileSync(new URL(p, import.meta.url), 'utf8'), ctx);
  }
  await settle();
  assert.equal(observedOptions.attributeFilter.includes('style'), false);
  assert.equal(observedOptions.attributeFilter.includes('class'), false);
  assert.equal(classifyCalls, 1, 'initial load classifies login form once');
  assert.ok(treeWalkerScans >= 1, 'initial load runs real TreeWalker over 10,000 nodes');
  assert.ok(treeWalkerNodesVisited >= nodeCount, 'initial TreeWalker visits all bulk nodes');
  treeWalkerScans = 0;
  treeWalkerNodesVisited = 0;

  // Simulate 5 s @ 60 Hz CSS style/class toggles + scroll/resize events on clean DOM.
  for (let frame = 0; frame < styleToggleFrames; frame++) {
    const filtered = [
      { type: 'attributes', target: bulkNodes[frame % nodeCount], attributeName: 'style' },
      { type: 'attributes', target: bulkNodes[(frame + 1) % nodeCount], attributeName: 'class' },
    ].filter((rec) => observedOptions.attributeFilter.includes(rec.attributeName));
    if (filtered.length) {
      wakeupsFromCss += filtered.length;
      mutationCallback(filtered);
    }
    win.emit('scroll');
    if (frame % 30 === 0) win.emit('resize');
    const fn = nextFrame;
    nextFrame = undefined;
    fn?.();
  }
  await settle();
  assert.equal(treeWalkerScans, 0, '300 scroll/resize frames on clean DOM must run 0 TreeWalker scans');
  assert.equal(treeWalkerNodesVisited, 0, '300 scroll/resize frames on clean DOM must visit 0 nodes');

  // Drain all scheduled QR passes and verify per-pass byte budget & single-pass caching.
  let qrPasses = 0;
  while (true) {
    const pending = timers.splice(0).filter((t) => !t.cancelled);
    if (!pending.length) break;
    qrPassBytes = 0;
    for (const entry of pending) entry.fn();
    await settle();
    if (qrPassBytes > 0) {
      qrPasses++;
      maxQrPassBytes = Math.max(maxQrPassBytes, qrPassBytes);
    }
  }

  assert.equal(wakeupsFromCss, 0, '60 Hz style/class toggles must produce 0 observer wakeups');
  assert.equal(classifyCalls, 1, '300 scroll frames on unchanged DOM must reuse cached classification (0 extra IPC)');
  assert.equal(qrProbeCalls, imageCount, 'each of 32 non-QR images must be probed exactly once');
  assert.ok(maxQrPassBytes < 1024 * 1024, `max QR IPC pass must be < 1 MiB, got ${maxQrPassBytes}`);
  assert.ok(maxQrPassBytes <= 512 * 1024, `max QR IPC pass must be <= 512 KiB, got ${maxQrPassBytes}`);

  // Emit concise measurable summary for baseline TSV record.
  process.stdout.write(
    `[P9] nodes=${nodeCount} images=${imageCount} cssWakeups=${wakeupsFromCss} ` +
    `classifyIpc=${classifyCalls} qrPasses=${qrPasses} qrProbes=${qrProbeCalls} ` +
    `maxQrPassBytes=${maxQrPassBytes} totalQrBytes=${totalQrBytes}\n`,
  );
});
