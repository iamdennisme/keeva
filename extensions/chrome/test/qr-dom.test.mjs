import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';

function createQrDomContext({ barcodeDetector, svgDrawThrows = false, taintGetImageData = false } = {}) {
  const elements = [];
  const createdUrls = [];
  const revokedUrls = [];
  const canvases = [];
  const serializeCalls = [];

  class MockNode {
    constructor(tagName) {
      this.tagName = tagName.toUpperCase();
      this.isConnected = true;
      this.nodeType = 1;
      this.attrs = {};
      this.children = [];
      this.childElementCount = 0;
      this.rect = { left: 20, top: 40, right: 220, bottom: 240, width: 200, height: 200 };
    }
    getBoundingClientRect() {
      return this.rect;
    }
    checkVisibility() {
      return true;
    }
    closest() {
      return null;
    }
    contains() {
      return false;
    }
    querySelector() {
      return null;
    }
    setAttribute(k, v) {
      this.attrs[k] = String(v);
    }
    getAttribute(k) {
      return this.attrs[k] ?? null;
    }
    cloneNode() {
      const copy = new MockNode(this.tagName);
      copy.attrs = { ...this.attrs };
      copy.childElementCount = this.childElementCount;
      return copy;
    }
  }

  class MockCanvas extends MockNode {
    constructor() {
      super('canvas');
      this.width = 200;
      this.height = 200;
      this.pixelValue = 255;
      this.drawn = [];
      this.contextCalls = [];
      this.imageDataReads = [];
      canvases.push(this);
    }
    getContext(type, options) {
      const canvas = this;
      canvas.contextCalls.push({ type, options });
      return {
        fillStyle: '',
        fillRect() {},
        drawImage(src, x, y, w, h) {
          if (svgDrawThrows && src._isSvgImage) throw new Error('tainted svg');
          canvas.drawn.push({ src, x, y, w, h });
          canvas.pixelValue = src._pixelValue ?? src.pixelValue ?? 123;
        },
        getImageData(_x, _y, w, h) {
          canvas.imageDataReads.push({ w, h });
          if (taintGetImageData || canvas.drawn.some((d) => d.src._tainted)) {
            throw new DOMException('Tainted', 'SecurityError');
          }
          const data = new Uint8ClampedArray(w * h * 4);
          for (let i = 0; i < w * h; i++) {
            const p = i * 4;
            data[p] = data[p + 1] = data[p + 2] = canvas.pixelValue;
            data[p + 3] = 255;
          }
          return { data };
        },
      };
    }
    toDataURL() {
      if (this.drawn.some((d) => d.src._tainted)) throw new DOMException('Tainted', 'SecurityError');
      return 'data:image/png;base64,iVBORw==';
    }
  }

  class MockImage extends MockNode {
    constructor() {
      super('img');
      this.complete = true;
      this.naturalWidth = 200;
      this.naturalHeight = 200;
      this._src = '';
    }
    set src(value) {
      this._src = value;
      this._isSvgImage = String(value).startsWith('blob:');
      queueMicrotask(() => this.onload?.());
    }
    get src() {
      return this._src;
    }
  }

  const doc = {
    querySelectorAll(selector) {
      return selector === 'img,canvas,svg' ? elements : [];
    },
    createElement(tag) {
      return tag === 'canvas' ? new MockCanvas() : new MockNode(tag);
    },
  };

  const ctx = vm.createContext({
    document: doc,
    innerWidth: 1000,
    innerHeight: 800,
    Blob,
    DOMException,
    Uint8Array,
    Uint8ClampedArray,
    btoa,
    Image: MockImage,
    XMLSerializer: class {
      serializeToString(node) {
        serializeCalls.push(node);
        return `<svg xmlns="${node.attrs.xmlns || ''}" width="${node.attrs.width || ''}" height="${node.attrs.height || ''}"></svg>`;
      }
    },
    URL: {
      createObjectURL() {
        const url = `blob:fixture/${createdUrls.length}`;
        createdUrls.push(url);
        return url;
      },
      revokeObjectURL(url) {
        revokedUrls.push(url);
      },
    },
    BarcodeDetector: barcodeDetector,
  });

  vm.runInContext(readFileSync(new URL('../qr_dom.js', import.meta.url), 'utf8'), ctx);
  return {
    qrDom: ctx.KeevaQrDom,
    MockNode,
    MockCanvas,
    MockImage,
    elements,
    canvases,
    createdUrls,
    revokedUrls,
    serializeCalls,
  };
}

test('collectQrCandidates filters geometry, aspect ratio, hidden, offscreen and prioritizes canvas/svg/data over external img', () => {
  const f = createQrDomContext();
  const host = new f.MockNode('div');
  const insideHost = new f.MockImage();
  host.contains = (el) => el === insideHost;

  const externalImg = new f.MockImage();
  externalImg.src = 'https://cdn.example.test/photo.png';

  const dataImg = new f.MockImage();
  dataImg.src = 'data:image/png;base64,AA==';

  const tooSmall = new f.MockImage();
  tooSmall.rect = { left: 10, top: 10, right: 81, bottom: 81, width: 71, height: 71 };

  const tooBig = new f.MockImage();
  tooBig.rect = { left: 10, top: 10, right: 811, bottom: 811, width: 801, height: 801 };

  const banner = new f.MockImage();
  banner.rect = { left: 10, top: 10, right: 310, bottom: 110, width: 300, height: 100 };

  const offscreen = new f.MockImage();
  offscreen.rect = { left: 1200, top: 10, right: 1400, bottom: 210, width: 200, height: 200 };

  const hidden = new f.MockImage();
  hidden.checkVisibility = () => false;

  const loading = new f.MockImage();
  loading.complete = false;

  const tinyNatural = new f.MockImage();
  tinyNatural.naturalWidth = 32;
  tinyNatural.naturalHeight = 32;

  const validCanvas = new f.MockCanvas();
  const emptySvg = new f.MockNode('svg');
  const validSvg = new f.MockNode('svg');
  validSvg.childElementCount = 12;

  f.elements.push(
    insideHost, externalImg, tooSmall, tooBig, banner, offscreen,
    hidden, loading, tinyNatural, emptySvg, dataImg, validCanvas, validSvg,
  );
  assert.deepEqual([...f.qrDom.collectQrCandidates(host)], [dataImg, validCanvas, validSvg, externalImg]);
});

test('scanner ignores global BarcodeDetector and routes all probes through zeroized probeRemote', async () => {
  let detectorCalls = 0;
  class FakeBarcodeDetector {
    static async getSupportedFormats() { detectorCalls++; return ['qr_code']; }
    async detect() { detectorCalls++; return [{ rawValue: 'otpauth://totp/A:b?secret=AAAA' }]; }
  }

  const f = createQrDomContext({ barcodeDetector: FakeBarcodeDetector });
  const taintedImg = new f.MockImage();
  taintedImg._tainted = true;
  taintedImg.src = 'https://other.example.test/qr.png';
  const urlImg = new f.MockImage();
  urlImg._pixelValue = 11;
  urlImg.src = 'data:image/png;base64,url';
  const totpImg = new f.MockImage();
  totpImg._pixelValue = 33;
  totpImg.src = 'data:image/png;base64,totp';

  const probed = [];
  const scanner = f.qrDom.createQrScanner({
    probeRemote: async ({ luma, width, height }) => {
      probed.push({ firstByte: luma[0], luma, width, height });
      return { isTotp: luma[0] === 33 };
    },
  });

  f.elements.push(taintedImg, urlImg);
  const first = await scanner.scan(null, new WeakMap());
  assert.equal(first.target, null);
  assert.equal(detectorCalls, 0, 'plaintext BarcodeDetector path must never run');
  assert.equal(probed.length, 1);
  assert.equal(probed[0].firstByte, 11);
  assert.equal(probed[0].luma.every((b) => b === 0), true, 'luma must be zeroed after probe');

  const second = await scanner.scan(null, new WeakMap());
  assert.equal(second.target, null);
  assert.equal(probed.length, 1, 'cached non-TOTP and tainted images must not re-probe');

  f.elements.push(totpImg);
  const third = await scanner.scan(null, new WeakMap());
  assert.equal(third.target, totpImg);
  assert.equal(probed.length, 2);

  const saved = new WeakMap([[totpImg, third.sig]]);
  const fourth = await scanner.scan(null, saved);
  assert.equal(fourth.target, null);

  for (const tempCanvas of f.canvases) {
    assert.equal(tempCanvas.width, 0);
    assert.equal(tempCanvas.height, 0);
    assert.equal(tempCanvas.contextCalls.every((c) => c.type === '2d' && c.options?.willReadFrequently === true), true);
  }
});

test('scanner caps probes per pass at 6 and <=512KB estimated base64 IPC with followup scheduling', async () => {
  const f = createQrDomContext();
  for (let i = 0; i < 12; i++) {
    const img = new f.MockImage();
    img.naturalWidth = 256;
    img.naturalHeight = 256;
    img.src = `https://cdn.example.test/img-${i}.png`;
    f.elements.push(img);
  }

  let passBytes = 0;
  let passProbes = 0;
  const scanner = f.qrDom.createQrScanner({
    probeRemote: async ({ luma }) => {
      passProbes++;
      passBytes += Math.ceil(luma.length * 4 / 3);
      return { isTotp: false };
    },
  });

  const pass1 = await scanner.scan(null, new WeakMap());
  assert.equal(pass1.target, null);
  assert.equal(pass1.needsFollowup, true);
  assert.ok(passProbes <= 6, `expected <= 6 probes per pass, got ${passProbes}`);
  assert.ok(passBytes <= 512 * 1024, `expected <= 512KB per pass, got ${passBytes}`);

  passBytes = 0;
  passProbes = 0;
  const pass2 = await scanner.scan(null, new WeakMap());
  assert.equal(pass2.target, null);
  assert.ok(passProbes > 0 && passProbes <= 6);
  assert.ok(passBytes <= 512 * 1024);
});

test('scanner handles dynamic canvas retries and zeroes luma', async () => {
  const f = createQrDomContext();
  const canvas = new f.MockCanvas();
  canvas.pixelValue = 10;
  f.elements.push(canvas);

  const probes = [];
  const scanner = f.qrDom.createQrScanner({
    probeRemote: async ({ luma, width, height }) => {
      probes.push({ copy: luma.slice(), luma, width, height });
      return { isTotp: luma[0] === 99 };
    },
  });

  const pass1 = await scanner.scan(null, new WeakMap());
  assert.equal(pass1.target, null);
  assert.equal(pass1.needsFollowup, true);
  assert.equal(probes.length, 1);
  assert.equal(probes[0].luma.every((b) => b === 0), true, 'luma must be zeroed after probe');

  const pass2 = await scanner.scan(null, new WeakMap());
  assert.equal(pass2.target, null);
  assert.equal(pass2.needsFollowup, false);
  assert.equal(probes.length, 1);

  canvas.width = 220;
  canvas.pixelValue = 99;
  const pass3 = await scanner.scan(null, new WeakMap());
  assert.equal(pass3.target, canvas);
  assert.equal(probes.length, 2);
});

test('rasterizeToPng serializes SVG safely with object URL cleanup and returns null on taint', async () => {
  const f = createQrDomContext();
  const svg = new f.MockNode('svg');
  svg.childElementCount = 5;
  const png = await f.qrDom.rasterizeToPng(svg);
  assert.equal(png, 'data:image/png;base64,iVBORw==');
  assert.equal(f.createdUrls.length, 1);
  assert.deepEqual(f.revokedUrls, f.createdUrls);
  assert.equal(f.serializeCalls[0].attrs.xmlns, 'http://www.w3.org/2000/svg');

  const tainted = new f.MockImage();
  tainted._tainted = true;
  assert.equal(await f.qrDom.rasterizeToPng(tainted), null);
});

test('isRelevantQrMutation ignores style/class and unrelated spans while keeping QR element mutations', () => {
  const f = createQrDomContext();
  const host = new f.MockNode('div');
  const unrelated = new f.MockNode('span');
  const qrImg = new f.MockImage();

  assert.equal(
    f.qrDom.isRelevantQrMutation(
      { type: 'childList', target: new f.MockNode('div'), addedNodes: [unrelated], removedNodes: [] },
      { host, qrTarget: qrImg },
    ),
    false,
  );
  assert.equal(
    f.qrDom.isRelevantQrMutation(
      { type: 'attributes', target: qrImg, attributeName: 'style' },
      { host, qrTarget: qrImg },
    ),
    false,
  );
  assert.equal(
    f.qrDom.isRelevantQrMutation(
      { type: 'attributes', target: qrImg, attributeName: 'class' },
      { host, qrTarget: qrImg },
    ),
    false,
  );
  assert.equal(
    f.qrDom.isRelevantQrMutation(
      { type: 'attributes', target: qrImg, attributeName: 'src' },
      { host, qrTarget: qrImg },
    ),
    true,
  );
  assert.equal(
    f.qrDom.isRelevantQrMutation(
      { type: 'attributes', target: qrImg, attributeName: 'hidden' },
      { host, qrTarget: qrImg },
    ),
    true,
  );
  assert.equal(
    f.qrDom.isRelevantQrMutation(
      { type: 'childList', target: new f.MockNode('div'), addedNodes: [qrImg], removedNodes: [] },
      { host, qrTarget: null },
    ),
    true,
  );
});
