(() => {
  'use strict';

  const MIN_QR_PX = 72;
  const MAX_QR_PX = 800;
  const MAX_ASPECT = 1.35;
  const MAX_CANDIDATES = 40;
  const MAX_PROBES_PER_PASS = 6;
  const MAX_PROBE_IPC_BYTES_PER_PASS = 512 * 1024;
  const PROBE_EDGE = 256;
  const PROBE_PAD = 12;
  const CAPTURE_EDGE = 512;
  const CAPTURE_PAD = 16;

  function elementSignature(el, rect) {
    const tag = el?.tagName?.toUpperCase?.() || '';
    if (tag === 'IMG') {
      return `${el.currentSrc || el.src || ''}|${el.naturalWidth || 0}x${el.naturalHeight || 0}`;
    }
    if (tag === 'CANVAS') {
      return `${el.width || 0}x${el.height || 0}`;
    }
    if (tag === 'SVG') {
      const box = rect || el.getBoundingClientRect?.() || { width: 0, height: 0 };
      return `${el.childElementCount || 0}|${el.getAttribute?.('viewBox') || ''}|${Math.round(box.width)}x${Math.round(box.height)}`;
    }
    return '';
  }

  function aspectOk(width, height) {
    if (width <= 0 || height <= 0) return false;
    return Math.max(width / height, height / width) <= MAX_ASPECT;
  }

  function isQrCandidate(el, host) {
    if (!el || !el.isConnected || el === host || host?.contains?.(el)) return false;
    const tag = el.tagName?.toUpperCase?.();
    if (tag !== 'IMG' && tag !== 'CANVAS' && tag !== 'SVG') return false;
    if (el.closest?.('[inert],[hidden],[aria-hidden="true"]')) return false;
    if (el.checkVisibility && !el.checkVisibility({ visibilityProperty: true, opacityProperty: true })) {
      return false;
    }
    const rect = el.getBoundingClientRect?.();
    if (
      !rect ||
      rect.width < MIN_QR_PX ||
      rect.height < MIN_QR_PX ||
      rect.width > MAX_QR_PX ||
      rect.height > MAX_QR_PX ||
      !aspectOk(rect.width, rect.height)
    ) {
      return false;
    }
    if (rect.bottom <= 0 || rect.right <= 0 || rect.top >= innerHeight || rect.left >= innerWidth) {
      return false;
    }
    if (tag === 'IMG') {
      return (
        el.complete === true &&
        el.naturalWidth >= 48 &&
        el.naturalHeight >= 48 &&
        aspectOk(el.naturalWidth, el.naturalHeight)
      );
    }
    if (tag === 'CANVAS') {
      return el.width >= 48 && el.height >= 48 && aspectOk(el.width, el.height);
    }
    return Boolean(
      (el.childElementCount ?? 0) > 0 ||
        el.querySelector?.('rect,path,polygon,polyline,circle,image,use,g'),
    );
  }

  function candidatePriority(el) {
    const tag = el.tagName?.toUpperCase?.();
    if (tag === 'CANVAS' || tag === 'SVG') return 0;
    const src = String(el.currentSrc || el.src || '');
    return src.startsWith('data:') || src.startsWith('blob:') ? 0 : 1;
  }

  function collectQrCandidates(host) {
    const preferred = [];
    const fallback = [];
    for (const el of document.querySelectorAll('img,canvas,svg')) {
      if (!isQrCandidate(el, host)) continue;
      if (candidatePriority(el) === 0) preferred.push(el);
      else fallback.push(el);
      if (preferred.length >= MAX_CANDIDATES) break;
    }
    return [...preferred, ...fallback].slice(0, MAX_CANDIDATES);
  }

  function sourceDimensions(el) {
    const tag = el.tagName?.toUpperCase?.();
    if (tag === 'IMG') return { w: el.naturalWidth || 0, h: el.naturalHeight || 0 };
    if (tag === 'CANVAS') return { w: el.width || 0, h: el.height || 0 };
    const rect = el.getBoundingClientRect?.() || { width: 0, height: 0 };
    return { w: Math.round(rect.width), h: Math.round(rect.height) };
  }

  async function loadSvgImage(el, width, height) {
    const clone = el.cloneNode ? el.cloneNode(true) : el;
    if (clone.setAttribute) {
      if (!clone.getAttribute?.('xmlns')) clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
      clone.setAttribute('width', String(width));
      clone.setAttribute('height', String(height));
    }
    const svgText = new XMLSerializer().serializeToString(clone);
    const blob = new Blob([svgText], { type: 'image/svg+xml;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    try {
      const img = new Image();
      img.decoding = 'async';
      await new Promise((resolve, reject) => {
        img.onload = () => resolve();
        img.onerror = () => reject(new Error('svg'));
        img.src = url;
      });
      return img;
    } finally {
      URL.revokeObjectURL(url);
    }
  }

  async function drawElementToCanvas(el, maxEdge, pad) {
    const { w, h } = sourceDimensions(el);
    if (w <= 0 || h <= 0) return null;
    const innerMax = Math.max(16, maxEdge - pad * 2);
    const scale = Math.min(1, innerMax / Math.max(w, h));
    const innerW = Math.max(1, Math.round(w * scale));
    const innerH = Math.max(1, Math.round(h * scale));
    const canvas = document.createElement('canvas');
    canvas.width = innerW + pad * 2;
    canvas.height = innerH + pad * 2;
    const ctx = canvas.getContext?.('2d', { willReadFrequently: true });
    if (!ctx) {
      canvas.width = 0;
      canvas.height = 0;
      return null;
    }
    try {
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      const drawable = el.tagName?.toUpperCase?.() === 'SVG' ? await loadSvgImage(el, innerW, innerH) : el;
      ctx.drawImage(drawable, pad, pad, innerW, innerH);
      return canvas;
    } catch {
      canvas.width = 0;
      canvas.height = 0;
      return null;
    }
  }

  function extractLuma(canvas) {
    const ctx = canvas.getContext?.('2d', { willReadFrequently: true });
    if (!ctx) return { tainted: true };
    let imageData;
    try {
      imageData = ctx.getImageData(0, 0, canvas.width, canvas.height);
    } catch {
      return { tainted: true };
    }
    const data = imageData.data;
    const width = canvas.width;
    const height = canvas.height;
    const luma = new Uint8Array(width * height);
    let hash = 0x811c9dc5;
    for (let i = 0, p = 0; i < luma.length; i++, p += 4) {
      const y = (data[p] * 77 + data[p + 1] * 150 + data[p + 2] * 29) >> 8;
      luma[i] = y;
      hash ^= y;
      hash = Math.imul(hash, 0x01000193);
    }
    data.fill(0);
    return { luma, width, height, hash: hash >>> 0 };
  }

  async function rasterizeToPng(el) {
    const canvas = await drawElementToCanvas(el, CAPTURE_EDGE, CAPTURE_PAD);
    if (!canvas) return null;
    try {
      return canvas.toDataURL('image/png');
    } catch {
      return null;
    } finally {
      canvas.width = 0;
      canvas.height = 0;
    }
  }

  function createQrScanner({ probeRemote } = {}) {
    const cache = new WeakMap();

    async function probeElement(el, sig, ipcBudget) {
      const cached = cache.get(el);
      const retries = cached && cached.sig === sig ? cached.canvasRetries : 0;
      const canvas = await drawElementToCanvas(el, PROBE_EDGE, PROBE_PAD);
      if (!canvas) {
        cache.set(el, { sig, hash: 0, status: 'unreadable', canvasRetries: retries + 1 });
        return { status: 'unreadable', ipcBytes: 0, deferred: false };
      }
      let luma;
      try {
        const extracted = extractLuma(canvas);
        if (extracted.tainted) {
          cache.set(el, { sig, hash: 0, status: 'tainted', canvasRetries: 99 });
          return { status: 'tainted', ipcBytes: 0, deferred: false };
        }
        luma = extracted.luma;
        const { hash, width, height } = extracted;
        const isCanvasEl = el.tagName?.toUpperCase?.() === 'CANVAS';
        if (isCanvasEl && cached && cached.sig === sig && cached.hash === hash) {
          cached.canvasRetries = retries + 1;
          return { status: cached.status, ipcBytes: 0, deferred: false };
        }
        const estIpcBytes = Math.ceil(luma.length * 4 / 3);
        if (ipcBudget.probes > 0 && ipcBudget.bytes + estIpcBytes > MAX_PROBE_IPC_BYTES_PER_PASS) {
          return { status: 'deferred', ipcBytes: 0, deferred: true };
        }
        let status = 'unreadable';
        if (typeof probeRemote === 'function') {
          const res = await probeRemote({ luma, width, height });
          status = res?.isTotp === true ? 'totp' : 'other';
          ipcBudget.bytes += estIpcBytes;
          ipcBudget.probes += 1;
        }
        cache.set(el, { sig, hash, status, canvasRetries: retries + 1 });
        return { status, ipcBytes: estIpcBytes, deferred: false };
      } finally {
        luma?.fill(0);
        canvas.width = 0;
        canvas.height = 0;
      }
    }

    async function scan(host, savedSigs) {
      const candidates = collectQrCandidates(host);
      const ipcBudget = { probes: 0, bytes: 0 };
      let needsFollowup = false;
      for (const el of candidates) {
        const sig = elementSignature(el);
        if (savedSigs?.get?.(el) === sig) continue;
        const cached = cache.get(el);
        const isCanvas = el.tagName?.toUpperCase?.() === 'CANVAS';
        if (cached && cached.sig === sig) {
          if (cached.status === 'totp') return { target: el, sig, needsFollowup: false };
          if (cached.status === 'tainted' || !isCanvas || cached.canvasRetries >= 2) continue;
        }
        if (ipcBudget.probes >= MAX_PROBES_PER_PASS || ipcBudget.bytes >= MAX_PROBE_IPC_BYTES_PER_PASS) {
          needsFollowup = true;
          break;
        }
        const outcome = await probeElement(el, sig, ipcBudget);
        if (outcome.deferred) {
          needsFollowup = true;
          break;
        }
        if (outcome.status === 'totp') return { target: el, sig, needsFollowup: false };
        if (isCanvas && (cache.get(el)?.canvasRetries ?? 0) < 2) needsFollowup = true;
      }
      return { target: null, sig: '', needsFollowup };
    }

    return { scan };
  }

  function isQrElementNode(node, host) {
    if (!node || node === host || host?.contains?.(node) || (node.nodeType !== undefined && node.nodeType !== 1)) {
      return false;
    }
    const tag = node.tagName?.toUpperCase?.();
    if (tag === 'IMG' || tag === 'CANVAS' || tag === 'SVG') return true;
    return Boolean(node.querySelector?.('img,canvas,svg'));
  }

  function isRelevantQrMutation(record, { host, qrTarget } = {}) {
    const target = record.target;
    if (!target || target === host || host?.contains?.(target)) return false;
    if (record.type === 'attributes') {
      const attr = record.attributeName;
      if (attr === 'src' || attr === 'srcset' || attr === 'width' || attr === 'height' || attr === 'viewBox') {
        const tag = target.tagName?.toUpperCase?.();
        return tag === 'IMG' || tag === 'CANVAS' || tag === 'SVG' || Boolean(qrTarget && target.contains?.(qrTarget));
      }
      if (attr === 'hidden' || attr === 'inert' || attr === 'aria-hidden') {
        return Boolean(isQrElementNode(target, host) || (qrTarget && (target === qrTarget || target.contains?.(qrTarget))));
      }
      return false;
    }
    if (record.type !== 'childList') return false;
    if (qrTarget && !qrTarget.isConnected) return true;
    const tag = target.tagName?.toUpperCase?.();
    if (tag === 'SVG') return true;
    return [...(record.addedNodes || []), ...(record.removedNodes || [])].some((node) => isQrElementNode(node, host));
  }

  globalThis.KeevaQrDom = Object.freeze({
    elementSignature,
    isQrCandidate,
    collectQrCandidates,
    rasterizeToPng,
    createQrScanner,
    isRelevantQrMutation,
  });
})();
