(() => {
  'use strict';
  const t = (key, subs) => globalThis.KeevaI18n?.t(key, subs) ?? (globalThis.chrome?.i18n?.getMessage?.(key, subs) || key);
  const { initialField, samePlan, fallbackPlanFromRole } = KeevaForms;
  const {
    isHtmlDocument,
    isOpaqueOrigin,
    queryInputsDeep,
    activeElementDeep,
    collectCaptureGroupFor,
    createFormClassifier,
    plan,
    webTotpFields,
    isRelevantMutation,
    isToggleOrResetButton,
    isNativeFormSubmitButton,
    extractActionLabel,
    RELEVANT_ATTRS,
    SUBMIT_BUTTON_SEL,
    ACTION_BUTTON_SEL,
  } = KeevaContentDom;
  if (!isHtmlDocument() || !chrome.runtime?.id) return;
  const qrDom = globalThis.KeevaQrDom;
  let host = null, root = null, surface = null, trigger = null, panel = null, toast = null, qrBadge = null, qrLabel = null;
  let credBanner = null, credHeading = null, credOrigin = null, credBody = null, credClose = null;
  let credOffer = null, credBusy = false, credMode = 'save', credSelectedToken = '', credTitleValue = '', credUserValue = '';
  let credDismissTimer, lastCaptureOwner = null, lastCaptureAt = 0, lastStageOwner = null, lastStageAt = 0;
  let anchor, selection, menu, scheduled, frameId, observer = null, disposed = false;
  let appearance, appearanceRequested = false, cancelledTarget, hoverField, toastTimer;
  let placeSeq = 0, focusSeq = 0, pendingPositionOnly = true, pendingForceScan = false;
  let qrTarget = null, qrTargetSig = '', qrState = 'idle', qrContextKey = null, qrScanTimer, qrScanRunning = false;
  const savedQrSigs = new WeakMap();
  const hasDocumentInputs = () => queryInputsDeep(host).length > 0;
  const hasDocumentMedia = () => Boolean(qrDom && document.querySelectorAll('img,canvas,svg').length > 0);
  let hasInputs = hasDocumentInputs();
  let hasMedia = hasDocumentMedia();

  function isContextInvalidated(error) {
    return !chrome.runtime?.id || /extension context invalidated/i.test(String(error?.message ?? error ?? ''));
  }

  async function send(message) {
    if (disposed || !chrome.runtime?.id) {
      dispose();
      return { status: 'offline' };
    }
    try {
      return await chrome.runtime.sendMessage(message);
    } catch (error) {
      if (isContextInvalidated(error)) dispose();
      return { status: 'offline' };
    }
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    clearTimeout(toastTimer);
    toastTimer = undefined;
    clearTimeout(qrScanTimer);
    qrScanTimer = undefined;
    clearTimeout(credDismissTimer);
    credDismissTimer = undefined;
    if (frameId !== undefined) {
      globalThis.cancelAnimationFrame?.(frameId);
      frameId = undefined;
    }
    scheduled = false;
    observer?.disconnect?.();
    observer = null;
    document.removeEventListener?.('pointerdown', onPointerDown, true);
    document.removeEventListener?.('focusin', move, true);
    document.removeEventListener?.('pointerover', move, true);
    document.removeEventListener?.('load', onDocumentLoad, true);
    document.removeEventListener?.('submit', onFormSubmit, true);
    document.removeEventListener?.('click', onDocumentClick, true);
    document.removeEventListener?.('keydown', onDocumentKeyDown, true);
    document.removeEventListener?.('visibilitychange', onVisibilityChange);
    window.removeEventListener?.('scroll', onViewportChange, true);
    window.removeEventListener?.('resize', onViewportChange);
    window.removeEventListener?.('pagehide', onPageHide);
    try { chrome.runtime?.onMessage?.removeListener?.(onRuntimeMessage); } catch {}
    close(false, false);
    formClassifier.invalidate();
    anchor = null;
    hoverField = null;
    qrTarget = null;
    qrTargetSig = '';
    qrState = 'idle';
    qrContextKey = null;
    credOffer = null;
    credBusy = false;
    lastCaptureOwner = null;
    lastCaptureAt = 0;
    lastStageOwner = null;
    lastStageAt = 0;
    if (trigger) trigger.hidden = true;
    if (panel) panel.hidden = true;
    if (toast) toast.hidden = true;
    if (qrBadge) qrBadge.hidden = true;
    if (credBanner) credBanner.hidden = true;
    host?.remove?.();
    host = root = surface = trigger = panel = toast = qrBadge = qrLabel = null;
    credBanner = credHeading = credOrigin = credBody = credClose = null;
  }

  const formClassifier = createFormClassifier(send);

  function ensureUi() {
    if (disposed) return false;
    if (host) return true;
    const el = document.createElement('div');
    if (!el?.style || typeof el.attachShadow !== 'function') return false;
    el.style.cssText =
      'all:initial!important;display:block!important;position:fixed!important;inset:0!important;pointer-events:none!important;z-index:2147483647!important';
    root = el.attachShadow({ mode: 'closed' });
    const sheet = document.createElement('style');
    sheet.textContent = KeevaAssets.css;
    surface = document.createElement('div');
    trigger = document.createElement('button');
    trigger.type = 'button';
    trigger.className = 'kl-trigger';
    trigger.hidden = true;
    trigger.setAttribute('aria-label', t('trigger_select_account'));
    trigger.setAttribute('aria-haspopup', 'dialog');
    trigger.setAttribute('aria-expanded', 'false');
    trigger.style.cssText =
      'position:fixed;pointer-events:auto;box-sizing:border-box;padding:0;margin:0;width:26px;height:26px';
    const mark = document.createElement('img');
    mark.src = KeevaAssets.brandUrl;
    mark.alt = '';
    mark.width = mark.height = 20;
    trigger.append(mark);
    panel = document.createElement('div');
    panel.hidden = true;
    panel.style.cssText =
      'position:fixed;pointer-events:auto;display:flex;flex-direction:column;width:min(340px, 96vw);max-height:70vh;overflow:visible';
    toast = document.createElement('div');
    toast.className = 'kl-toast';
    toast.hidden = true;
    toast.setAttribute('role', 'status');
    qrBadge = document.createElement('button');
    qrBadge.type = 'button';
    qrBadge.className = 'kl-qr-badge';
    qrBadge.hidden = true;
    qrBadge.style.cssText = 'position:fixed;pointer-events:auto;box-sizing:border-box;margin:0';
    const qrMark = document.createElement('img');
    qrMark.src = KeevaAssets.brandUrl;
    qrMark.alt = '';
    qrMark.width = qrMark.height = 18;
    qrLabel = document.createElement('span');
    qrLabel.textContent = t('qr_save_to_keeva');
    qrBadge.setAttribute('aria-label', t('qr_save_to_keeva'));
    qrBadge.setAttribute('aria-busy', 'false');
    qrBadge.append(qrMark, qrLabel);

    credBanner = document.createElement('section');
    credBanner.className = 'kl-cred-banner';
    credBanner.hidden = true;
    credBanner.setAttribute('role', 'dialog');
    credBanner.setAttribute('aria-label', t('web_cred_banner_label'));
    const credHeader = document.createElement('header');
    credHeader.className = 'kl-header';
    const credBrand = document.createElement('img');
    credBrand.className = 'kl-brand';
    credBrand.src = KeevaAssets.brandUrl;
    credBrand.alt = '';
    credBrand.width = credBrand.height = 22;
    const credLabels = document.createElement('div');
    credLabels.className = 'kl-labels';
    credHeading = document.createElement('strong');
    credHeading.className = 'kl-heading';
    credOrigin = document.createElement('bdi');
    credOrigin.className = 'kl-origin';
    credOrigin.dir = 'ltr';
    credLabels.append(credHeading, credOrigin);
    credClose = document.createElement('button');
    credClose.type = 'button';
    credClose.className = 'kl-close';
    credClose.setAttribute('aria-label', t('close'));
    if (globalThis.KeevaUIViews?.createIcon) {
      credClose.append(globalThis.KeevaUIViews.createIcon(document, 'close'));
    } else {
      credClose.textContent = '×';
    }
    credHeader.append(credBrand, credLabels, credClose);
    credBody = document.createElement('div');
    credBody.className = 'kl-body';
    credBanner.append(credHeader, credBody);

    surface.append(trigger, panel, toast, qrBadge, credBanner);
    root.append(sheet, surface);
    host = el;

    qrBadge.addEventListener('click', onQrBadgeClick);
    credClose.addEventListener('click', onCredCloseClick);
    trigger.addEventListener('click', (event) => {
      if (event.isTrusted) menu ? close(true) : void openMenu(true);
    });
    root.addEventListener('keydown', (event) => {
      if (!event.isTrusted || event.key !== 'Escape') return;
      if (menu) {
        event.preventDefault();
        event.stopPropagation();
        close(true);
      } else if (credBanner && !credBanner.hidden && credOffer) {
        event.preventDefault();
        event.stopPropagation();
        void dismissCredentialBanner();
      } else if (qrState === 'pending' && qrContextKey) {
        event.preventDefault();
        event.stopPropagation();
        const contextKey = qrContextKey;
        resetQrState();
        void send({ action: 'webTotpElement', op: 'cancel', contextKey });
      }
    });
    KeevaUI.applyAppearance(surface, appearance ?? {});
    if (!appearanceRequested && appearance === undefined) {
      appearanceRequested = true;
      void send({ action: 'appearance' }).then((view) => {
        if (disposed) return;
        if (view?.webTotpErrors) globalThis.KeevaUIViews?.configure?.(view.webTotpErrors);
        if (view?.appearance) theme(view.appearance);
      });
    }
    return !disposed;
  }

  function showToast(message) {
    if (disposed) return;
    clearTimeout(toastTimer);
    if (!ensureUi()) return;
    if (!host.isConnected) document.documentElement?.append(host);
    toast.textContent = [message.title, message.text].filter(Boolean).join(' · ');
    toast.dataset.tone = ['info', 'success', 'warning', 'error'].includes(message.tone) ? message.tone : 'info';
    toast.hidden = false;
    toastTimer = setTimeout(() => {
      if (toast) {
        toast.hidden = true;
        toast.textContent = '';
      }
    }, 3600);
  }

  function fillInputs(pairs) {
    const setValue = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    const expanded = [];
    for (const [target, value] of pairs) {
      if (Array.isArray(target)) {
        const chars = String(value);
        for (let i = 0; i < target.length; i++) {
          expanded.push([target[i], chars[i] ?? '']);
        }
      } else {
        expanded.push([target, value]);
      }
    }
    // Assign before dispatch. Page handlers may synchronously replace the entire form.
    for (const [input, value] of expanded) setValue.call(input, value);
    for (const [input] of expanded) {
      input.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
      input.dispatchEvent(new Event('change', { bubbles: true }));
    }
  }

  function focusedInputCandidate() {
    if (document.hidden || isOpaqueOrigin()) return null;
    const active = activeElementDeep();
    return active instanceof HTMLInputElement && active.isConnected ? active : null;
  }

  function fallbackFromSnapshot(snapshot, targetField = focusedInputCandidate()) {
    if (!targetField || !snapshot || snapshot.fallbackField !== targetField) return null;
    return fallbackPlanFromRole(targetField, snapshot.fallbackRole);
  }

  function collectionOf(snapshot) {
    return (snapshot?.groups || []).map((group) => group.form);
  }

  async function classify(fallbackField = focusedInputCandidate()) {
    const snapshot = await formClassifier.classify(host, fallbackField);
    if (typeof snapshot.inputCount === 'number') hasInputs = snapshot.inputCount > 0;
    return snapshot;
  }

  async function fillWebTotp(code) {
    if (disposed || isOpaqueOrigin() || typeof code !== 'string' || !/^\d{6,8}$/.test(code)) return { filled: false };
    const snapshot = await classify();
    if (disposed || isOpaqueOrigin()) return { filled: false };
    const fields = webTotpFields(snapshot.groups);
    const active = activeElementDeep();
    const target = fields.includes(active)
      ? active
      : fields.length === 1 ? fields[0] : null;
    if (!target) return { filled: false };
    fillInputs([[target, code]]);
    return { filled: true };
  }

  async function valid(marker, fieldSet, snapshot) {
    if (
      selection?.marker !== marker ||
      selection.plan.fieldSet !== fieldSet ||
      selection.href !== location.href ||
      selection.field.form !== selection.owner ||
      selection.owner?.action !== selection.action ||
      document.hidden
    ) {
      return false;
    }
    const targetSelection = selection;
    const resolved = snapshot ?? await classify(targetSelection.fallback ? targetSelection.field : null);
    if (
      selection !== targetSelection ||
      selection.marker !== marker ||
      selection.plan.fieldSet !== fieldSet ||
      selection.href !== location.href ||
      selection.field.form !== selection.owner ||
      selection.owner?.action !== selection.action ||
      document.hidden
    ) {
      return false;
    }
    const currentPlan = targetSelection.fallback
      ? fallbackFromSnapshot(resolved, targetSelection.field)
      : plan(collectionOf(resolved), targetSelection.field);
    return samePlan(targetSelection.plan, currentPlan);
  }

  function encodeBase64(bytes) {
    let binary = '';
    for (let i = 0; i < bytes.length; i += 0x8000) {
      binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
    }
    return btoa(binary);
  }

  const qrScanner = qrDom?.createQrScanner({
    async probeRemote({ luma, width, height }) {
      const reply = await send({ action: 'probeQr', width, height, luma: encodeBase64(luma) });
      return { isTotp: reply?.isTotp === true };
    },
  });

  function setQrBadgeLabel(text, { disabled = false, busy = false } = {}) {
    if (!qrBadge || !qrLabel) return;
    qrLabel.textContent = text;
    qrBadge.disabled = disabled;
    qrBadge.setAttribute('aria-busy', busy ? 'true' : 'false');
    qrBadge.setAttribute('aria-label', text);
  }

  function placeQrBadge() {
    if (
      disposed ||
      !qrDom ||
      !qrTarget ||
      !qrTarget.isConnected ||
      document.hidden ||
      menu ||
      isOpaqueOrigin() ||
      savedQrSigs.get(qrTarget) === qrTargetSig
    ) {
      if (qrBadge) qrBadge.hidden = true;
      return;
    }
    const rect = qrTarget.getBoundingClientRect?.();
    if (
      !rect ||
      rect.bottom <= 0 ||
      rect.right <= 0 ||
      rect.top >= innerHeight ||
      rect.left >= innerWidth ||
      !qrDom.isQrCandidate(qrTarget, host)
    ) {
      if (qrState === 'idle') qrTarget = null;
      if (qrBadge) qrBadge.hidden = true;
      return;
    }
    if (!ensureUi()) return;
    if (!host.isConnected) document.documentElement?.append(host);
    qrBadge.hidden = false;
    const badgeRect = qrBadge.getBoundingClientRect?.();
    const badgeW = badgeRect?.width > 0 ? badgeRect.width : 112;
    const badgeH = badgeRect?.height > 0 ? badgeRect.height : 30;
    const top = rect.top - badgeH - 6 >= 4
      ? rect.top - badgeH - 6
      : Math.min(innerHeight - badgeH - 4, rect.bottom + 6);
    const left = Math.max(4, Math.min(innerWidth - badgeW - 4, rect.right - badgeW));
    qrBadge.style.top = `${Math.max(4, top)}px`;
    qrBadge.style.left = `${left}px`;
  }

  function resetQrState() {
    qrState = 'idle';
    qrContextKey = null;
    setQrBadgeLabel(t('qr_save_to_keeva'));
    placeQrBadge();
  }

  function applyQrStatus(view) {
    const status = view?.status;
    if (status === 'webTotpUploading') {
      ensureUi();
      qrState = 'uploading';
      setQrBadgeLabel(t('qr_saving'), { disabled: true, busy: true });
    } else if (status === 'webTotpLocked') {
      ensureUi();
      qrState = 'locked';
      setQrBadgeLabel(t('qr_unlock_keeva'));
    } else if (status === 'webTotpPending') {
      ensureUi();
      qrState = 'pending';
      setQrBadgeLabel(t('qr_confirm_in_keeva'), { disabled: true });
    } else if (status === 'webTotpSaved') {
      if (qrTarget && qrTargetSig) savedQrSigs.set(qrTarget, qrTargetSig);
      qrTarget = null;
      qrTargetSig = '';
      resetQrState();
      return;
    } else {
      resetQrState();
      return;
    }
    placeQrBadge();
  }

  async function runQrScan() {
    qrScanTimer = undefined;
    if (disposed || !qrScanner || qrScanRunning || document.hidden || isOpaqueOrigin() || qrState !== 'idle') return;
    if (
      qrTarget &&
      qrTarget.isConnected &&
      qrDom.elementSignature(qrTarget) === qrTargetSig &&
      qrDom.isQrCandidate(qrTarget, host) &&
      savedQrSigs.get(qrTarget) !== qrTargetSig
    ) {
      placeQrBadge();
      return;
    }
    qrScanRunning = true;
    try {
      const result = await qrScanner.scan(host, savedQrSigs);
      if (disposed || qrState !== 'idle') return;
      qrTarget = result.target;
      qrTargetSig = result.sig;
      placeQrBadge();
      if (!result.target && result.needsFollowup) scheduleQrScan(600);
    } finally {
      qrScanRunning = false;
    }
  }

  function scheduleQrScan(delay = 250) {
    if (disposed || !qrScanner || isOpaqueOrigin() || document.hidden || qrState !== 'idle') return;
    clearTimeout(qrScanTimer);
    qrScanTimer = setTimeout(() => { void runQrScan(); }, delay);
  }

  function close(restore = false, notifyWorker = true) {
    const old = selection;
    selection = null;
    menu?.destroy();
    menu = null;
    if (panel) panel.hidden = true;
    if (trigger) trigger.setAttribute('aria-expanded', 'false');
    if (old) {
      if (notifyWorker) void send({ action: 'field', op: 'close', marker: old.marker });
      if (restore && old.field.isConnected) old.field.focus({ preventScroll: true });
    }
    placeQrBadge();
  }

  function positionTriggerAndPanel(rect) {
    if (disposed) return;
    const visible =
      rect &&
      rect.bottom > 0 &&
      rect.right > 0 &&
      rect.top < innerHeight &&
      rect.left < innerWidth &&
      !document.hidden &&
      !cancelledTarget;
    if (!visible) {
      if (trigger) trigger.hidden = true;
      if (menu && !selection?.fallback) close();
      placeQrBadge();
      return;
    }
    if (!ensureUi()) return;
    trigger.hidden = false;
    if (!host.isConnected) document.documentElement?.append(host);
    const size = Math.max(24, Math.min(30, Math.round(rect.height - 4)));
    trigger.style.width = trigger.style.height = `${size}px`;
    trigger.style.left = `${Math.max(0, Math.min(innerWidth - size, rect.right - size - 4))}px`;
    trigger.style.top = `${Math.max(0, Math.min(innerHeight - size, rect.top + (rect.height - size) / 2))}px`;
    panel.style.left = `${Math.max(4, Math.min(rect.left, innerWidth - Math.min(340, innerWidth * 0.96) - 4))}px`;
    const below = innerHeight - rect.bottom;
    const above = below < 280 && rect.top > below;
    const available = above ? rect.top : below;
    panel.style.top = above ? 'auto' : `${Math.max(0, rect.bottom + 4)}px`;
    panel.style.bottom = above ? `${Math.max(0, innerHeight - rect.top + 4)}px` : 'auto';
    panel.style.maxHeight = `${Math.max(120, Math.min(Math.round(innerHeight * 0.7), Math.floor(available - 12)))}px`;
    placeQrBadge();
  }

  function repositionAnchorOnly() {
    if (
      selection &&
      (selection.href !== location.href ||
        selection.field.form !== selection.owner ||
        selection.owner?.action !== selection.action ||
        document.hidden)
    ) {
      close();
    }
    positionTriggerAndPanel(anchor?.isConnected ? anchor.getBoundingClientRect() : null);
  }

  async function applyPlacement(snapshot) {
    if (disposed) return;
    const collection = collectionOf(snapshot);
    if (selection && !(await valid(selection.marker, selection.plan.fieldSet, snapshot))) close();
    if (disposed) return;
    if (hoverField) {
      const hovered = hoverField;
      hoverField = null;
      if (hovered.isConnected && plan(collection, hovered)) {
        cancelledTarget = false;
        anchor = hovered;
      }
    }
    if (!plan(collection, anchor)) anchor = initialField(collection);
    positionTriggerAndPanel(anchor?.getBoundingClientRect());
  }

  async function place(snapshot) {
    scheduled = false;
    if (disposed) return snapshot;
    const seq = ++placeSeq;
    const fallbackTarget = selection?.fallback ? selection.field : focusedInputCandidate();
    const resolved = snapshot ?? await classify(fallbackTarget);
    if (disposed || seq !== placeSeq) return resolved;
    await applyPlacement(resolved);
    return resolved;
  }

  function schedule(positionOnly = false, forceScan = false) {
    if (disposed) return;
    if (!positionOnly) pendingPositionOnly = false;
    if (forceScan) pendingForceScan = true;
    if (!scheduled) {
      scheduled = true;
      frameId = requestAnimationFrame(() => {
        frameId = undefined;
        if (disposed) return;
        const posOnly = pendingPositionOnly;
        const force = pendingForceScan;
        pendingPositionOnly = true;
        pendingForceScan = false;
        if (posOnly && !force) {
          scheduled = false;
          const cached = formClassifier.cached();
          if (cached) void applyPlacement(cached);
          else repositionAnchorOnly();
          return;
        }
        if (force || hasInputs || anchor || selection) {
          void place();
        } else {
          scheduled = false;
          if (qrTarget) placeQrBadge();
        }
      });
    }
  }

  function positionPanelFor(field) {
    if (!ensureUi()) return false;
    if (!host.isConnected) document.documentElement?.append(host);
    const rect = field?.getBoundingClientRect?.();
    if (!rect || rect.bottom <= 0 || rect.right <= 0 || rect.top >= innerHeight || rect.left >= innerWidth) {
      return false;
    }
    panel.style.left = `${Math.max(4, Math.min(rect.left, innerWidth - Math.min(340, innerWidth * 0.96) - 4))}px`;
    const below = innerHeight - rect.bottom;
    const above = below < 280 && rect.top > below;
    const available = above ? rect.top : below;
    panel.style.top = above ? 'auto' : `${Math.max(0, rect.bottom + 4)}px`;
    panel.style.bottom = above ? `${Math.max(0, innerHeight - rect.top + 4)}px` : 'auto';
    panel.style.maxHeight = `${Math.max(120, Math.min(Math.round(innerHeight * 0.7), Math.floor(available - 12)))}px`;
    return true;
  }

  async function begin(contextKey, { allowFallback = false } = {}) {
    if (disposed) return null;
    close();
    const focused = allowFallback ? focusedInputCandidate() : null;
    const snapshot = await classify(focused);
    if (disposed) return null;
    await applyPlacement(snapshot);
    if (disposed) return null;
    const collection = collectionOf(snapshot);
    let targetField = anchor;
    let targetPlan = plan(collection, targetField);
    let fallback = false;
    if ((!targetPlan || !trigger || trigger.hidden) && allowFallback) {
      const focusedPlan = fallbackFromSnapshot(snapshot, focused);
      if (focused && focusedPlan && positionPanelFor(focused)) {
        targetField = focused;
        targetPlan = focusedPlan;
        fallback = true;
      }
    }
    if (!targetPlan || (!fallback && (!trigger || trigger.hidden))) return null;
    selection = {
      contextKey,
      marker: [...crypto.getRandomValues(new Uint8Array(16))]
        .map((n) => n.toString(16).padStart(2, '0'))
        .join(''),
      field: targetField,
      plan: targetPlan,
      owner: targetField.form,
      action: targetField.form?.action,
      href: location.href,
      intent: 'fill',
      fallback,
    };
    return snapshot;
  }

  async function operate(op, params = {}, initialSnapshot) {
    const current = selection;
    if (disposed || !current || !(await valid(current.marker, current.plan.fieldSet, initialSnapshot))) return { status: 'cancelled' };
    const allowTotpCopy = op === 'release' && current.plan.fieldSet === 'totp' && current.intent === 'fill' && params.intent === 'copyTotp';
    if (op === 'release' && params.intent !== current.intent && !allowTotpCopy) return { status: 'cancelled' };
    if (op === 'query' || op === 'retry') current.intent = params.intent ?? 'fill';
    const view = await send({
      action: 'field',
      op: op === 'retry' ? 'query' : op,
      marker: current.marker,
      fieldSet: current.plan.fieldSet,
      intent: allowTotpCopy ? 'copyTotp' : current.intent,
      pair: params.pair === true,
      resetHost: op === 'retry' && params.pair === true && params.resetHost === true,
      launch: op === 'retry' && params.launch === true,
      pairingId: params.pairingId,
      search: params.search,
      entryToken: params.entryToken,
      confirmationToken: params.confirmationToken,
      ...(op === 'unlock' && params.openWindow === true ? { openWindow: true } : {}),
    });
    if (disposed || current !== selection) return { status: 'cancelled' };
    if (view.status === 'confirmation' && view.intent === 'copyTotp') current.intent = 'copyTotp';
    if (view.status === 'filled') {
      const snapshot = await classify(null);
      if (disposed) return { status: 'cancelled' };
      const group = collectionOf(snapshot).find((form) => Object.values(form).includes(current.field));
      const next = current.plan.fieldSet !== 'totp' && group?.totp && !group.totp.value ? group.totp : null;
      const inline = Boolean(menu);
      close(false, false);
      if (next) anchor = next;
      if (inline) (next || current.field).focus({ preventScroll: true });
      schedule();
    }
    let passkeyCandidates;
    if (
      menu &&
      (op === 'query' || op === 'retry') &&
      view.status === 'ready' &&
      (current.plan.fieldSet === 'username' || current.plan.fieldSet === 'usernamePassword') &&
      globalThis.KeevaPasskeyConditional?.isAvailable?.()
    ) {
      const refreshed = await globalThis.KeevaPasskeyConditional.refresh();
      if (disposed || current !== selection) return { status: 'cancelled' };
      if (Array.isArray(refreshed?.items) && refreshed.items.length > 0) {
        passkeyCandidates = refreshed.items;
      }
    }
    return {
      ...view,
      ...(passkeyCandidates ? { passkeyCandidates } : {}),
      origin: location.origin,
      fieldSet: current.plan.fieldSet,
      appearance,
    };
  }

  async function openMenu(pair = false, { allowFallback = false } = {}) {
    if (disposed) return;
    const snapshot = await begin(undefined, { allowFallback });
    if (disposed || !snapshot) return;
    const current = selection;
    panel.hidden = false;
    if (trigger && !trigger.hidden) trigger.setAttribute('aria-expanded', 'true');
    menu = KeevaUI.mount(panel, {
      appearance,
      origin: location.origin,
      fieldSet: current.plan.fieldSet,
      query: (params) => operate('query', params),
      release: (params) => operate('release', params),
      signPasskey: async ({ entryToken }) => {
        const res = await globalThis.KeevaPasskeyConditional?.sign?.(entryToken);
        if (res?.status === 'filled') close(false, false);
        return res || { status: 'cancelled' };
      },
      unlock: (params) => operate('unlock', params),
      retry: (params) => operate('retry', params),
      cancelPairing: (params) => operate('cancelPairing', params),
      getClientId: async () => {
        const res = await send({ action: 'clientId' });
        return typeof res?.clientId === 'string' ? res.clientId : null;
      },
      close: () => close(true),
    });
    placeQrBadge();
    menu.show({ status: 'connecting' });
    const view = await operate('query', { pair }, snapshot);
    if (!disposed && current === selection) menu?.show(view);
  }

  async function apply(message) {
    if (!(await valid(message.marker, message.fieldSet)) || selection.applied) return { valid: false };
    const expected = selection.plan.targets;
    const fields = message.fields;
    if (
      !fields ||
      Object.keys(fields).length !== Object.keys(expected).length ||
      !Object.keys(expected).every((role) => typeof fields[role] === 'string')
    )
      return { valid: false };
    selection.applied = true;
    fillInputs(Object.entries(expected).map(([role, input]) => [input, fields[role]]));
    return { valid: true };
  }

  function move(event) {
    if (disposed || !event.isTrusted || selection || event.target === host) return;
    const field = event.composedPath?.()[0] ?? event.target;
    if (event.type === 'pointerover') {
      if (field instanceof HTMLInputElement && (field !== anchor || cancelledTarget)) {
        hasInputs = true;
        hoverField = field;
        schedule();
      }
      return;
    }
    hoverField = null;
    if (field instanceof HTMLInputElement) {
      hasInputs = true;
      const seq = ++focusSeq;
      void classify(field).then((snapshot) => {
        if (disposed || seq !== focusSeq || selection) return;
        const matched = Boolean(plan(collectionOf(snapshot), field));
        cancelledTarget = !matched;
        if (matched) {
          anchor = field;
          void send({ action: 'focus' });
        } else if (fallbackFromSnapshot(snapshot, field)) {
          void send({ action: 'focus' });
        }
        schedule(true);
      });
    } else if (hasInputs || anchor) {
      cancelledTarget = false;
      schedule(true);
    }
  }

  function theme(value) {
    if (value === undefined && appearance !== undefined) return;
    appearance = value;
    if (surface) KeevaUI.applyAppearance(surface, value);
  }

  async function handlePopupCommandAsync(msg) {
    const isOpen = msg.command === 'open' || msg.opening === true;
    if (!isOpen && (!selection || selection.contextKey !== msg.contextKey)) {
      return { status: 'cancelled' };
    }
    if (msg.command === 'close') {
      close();
      return { status: 'cancelled' };
    }
    const snapshot = isOpen ? await begin(msg.contextKey, { allowFallback: true }) : undefined;
    if (isOpen && !snapshot) {
      return { status: 'unsupported' };
    }
    return operate(msg.command === 'open' ? 'query' : msg.command, msg, snapshot);
  }

  async function describeDocument() {
    if (disposed || isOpaqueOrigin()) return { supported: false, hasTotp: false, focused: false };
    const focused = focusedInputCandidate();
    const snapshot = await classify(focused);
    if (disposed) return { supported: false, hasTotp: false, focused: false };
    await applyPlacement(snapshot);
    if (disposed) return { supported: false, hasTotp: false, focused: false };
    const fallback = fallbackFromSnapshot(snapshot, focused);
    const active = activeElementDeep();
    return {
      supported: Boolean((trigger && !trigger.hidden) || fallback),
      hasTotp: webTotpFields(snapshot.groups).length > 0,
      focused: document.hasFocus() && (active === anchor || (Boolean(fallback) && active === focused)),
      ...(snapshot.failed ? { classifierFailed: true } : {}),
    };
  }

  function handleDocumentMessage(msg, respond) {
    if (disposed) return;
    if (msg.op === 'fillWebTotp') {
      void fillWebTotp(msg.code).then(respond, () => respond({ filled: false }));
      return true;
    }
    if (msg.op === 'attest') {
      if (globalThis.__keevaAttestInstalled) return;
      void send({ action: 'identity' }).then(respond);
      return true;
    }
    if (msg.op === 'validate') {
      void valid(msg.marker, msg.fieldSet).then((ok) => respond({ valid: ok }), () => respond({ valid: false }));
      return true;
    }
    if (msg.op === 'apply') {
      void apply(msg).then(respond, () => respond({ valid: false }));
      return true;
    }
    if (msg.op === 'shortcut') {
      void openMenu(false, { allowFallback: true });
      return respond({});
    }
    if (msg.op === 'describe') {
      void describeDocument().then(respond, () => respond({ supported: false, hasTotp: false, focused: false }));
      return true;
    }
    if (msg.op === 'popup') {
      void handlePopupCommandAsync(msg).then(respond, () => respond({ status: 'offline' }));
      return true;
    }
  }

  async function onQrBadgeClick(event) {
    if (disposed || !event.isTrusted || !qrDom || !qrTarget || isOpaqueOrigin()) return;
    if (qrState === 'idle') {
      const target = qrTarget;
      const sig = qrDom.elementSignature(target);
      if (savedQrSigs.get(target) === sig) {
        placeQrBadge();
        return;
      }
      const keyBytes = crypto.getRandomValues(new Uint8Array(12));
      const contextKey = `inline-${[...keyBytes].map((n) => n.toString(16).padStart(2, '0')).join('')}`;
      qrContextKey = contextKey;
      qrState = 'uploading';
      setQrBadgeLabel(t('qr_saving'), { disabled: true, busy: true });
      const imageDataUrl = await qrDom.rasterizeToPng(target);
      if (disposed || qrContextKey !== contextKey || qrState !== 'uploading') return;
      if (!imageDataUrl) {
        resetQrState();
        showToast({ title: t('web_totp_err_unreadable_image_text'), text: t('qr_read_failed_hint'), tone: 'warning' });
        return;
      }
      const view = await send({ action: 'webTotpElement', op: 'begin', contextKey, imageDataUrl });
      if (disposed || qrContextKey !== contextKey) return;
      applyQrStatus(view);
    } else if (qrState === 'locked' && qrContextKey) {
      const contextKey = qrContextKey;
      qrState = 'uploading';
      setQrBadgeLabel(t('waiting_unlock'), { disabled: true, busy: true });
      const view = await send({ action: 'webTotpElement', op: 'unlock', contextKey });
      if (disposed || qrContextKey !== contextKey) return;
      applyQrStatus(view);
    }
  }

  function clearNode(el) {
    if (!el) return;
    if (typeof el.replaceChildren === 'function') el.replaceChildren();
    else if (Array.isArray(el.children)) el.children.length = 0;
  }

  function hideCredBanner() {
    clearTimeout(credDismissTimer);
    credDismissTimer = undefined;
    credOffer = null;
    credBusy = false;
    clearNode(credBody);
    if (credBanner) credBanner.hidden = true;
  }

  function formatOriginLabel(originStr) {
    if (!originStr) return '';
    try {
      return new URL(originStr).host || originStr;
    } catch {
      return originStr;
    }
  }

  function makeCredIcon(name) {
    if (globalThis.KeevaUIViews?.createIcon) {
      return globalThis.KeevaUIViews.createIcon(document, name);
    }
    const span = document.createElement('span');
    span.textContent = name === 'check' ? '✓' : name === 'warning' ? '!' : '•';
    return span;
  }

  function renderCredStrip({ icon, tone = '', title, subtitle = '' }) {
    const strip = document.createElement('div');
    strip.className = 'kl-strip';
    strip.setAttribute('role', 'status');
    const iconWrap = document.createElement('span');
    iconWrap.className = tone ? `kl-strip-icon ${tone}` : 'kl-strip-icon';
    iconWrap.append(makeCredIcon(icon));
    const body = document.createElement('div');
    body.className = 'kl-strip-body';
    const titleEl = document.createElement('strong');
    titleEl.className = 'kl-strip-text';
    titleEl.textContent = title;
    const subEl = document.createElement('small');
    subEl.className = 'kl-strip-sub';
    subEl.textContent = subtitle;
    body.append(titleEl, subEl);
    strip.append(iconWrap, body);
    return strip;
  }

  function renderCredLoading(text) {
    const row = document.createElement('div');
    row.className = 'kl-loading';
    row.setAttribute('role', 'status');
    const spinner = document.createElement('span');
    spinner.className = 'kl-spinner';
    spinner.setAttribute('aria-hidden', 'true');
    const label = document.createElement('span');
    label.className = 'kl-loading-text';
    label.textContent = text;
    row.append(spinner, label);
    return row;
  }

  function renderCredBanner() {
    if (disposed || !credOffer || !credBanner || !credBody) return;
    const view = credOffer;
    const status = view.status;
    clearNode(credBody);
    credOrigin.textContent = formatOriginLabel(view.origin || location.origin);

    if (status === 'saved') {
      const updated = view.mode === 'updated';
      credHeading.textContent = 'Keeva';
      const detail = updated
        ? t('web_cred_history_kept')
        : [view.title, view.username].filter(Boolean).join(' · ');
      credBody.append(
        renderCredStrip({
          icon: 'check',
          title: updated ? t('web_cred_updated_title') : t('web_cred_saved_title'),
          subtitle: detail,
        }),
      );
      credBanner.hidden = false;
      clearTimeout(credDismissTimer);
      credDismissTimer = setTimeout(() => hideCredBanner(), 2400);
      return;
    }

    if (status === 'error') {
      const resolved = globalThis.KeevaUIViews?.resolveWebCredentialToast?.(view);
      credHeading.textContent = 'Keeva';
      credBody.append(
        renderCredStrip({
          icon: 'error',
          tone: 'error',
          title: resolved?.title || t('web_cred_err_save_failed_title'),
          subtitle: resolved?.text || '',
        }),
      );
      credBanner.hidden = false;
      clearTimeout(credDismissTimer);
      return;
    }

    if (credBusy || status === 'saving') {
      credHeading.textContent = credMode === 'update' ? t('web_cred_updating_heading') : t('web_cred_saving_heading');
      credBody.append(renderCredLoading((status === 'locked' || view.vaultLocked) ? t('waiting_unlock') : t('web_cred_saving_status')));
      credBanner.hidden = false;
      return;
    }

    if (status === 'locked' || view.vaultLocked) {
      credHeading.textContent = 'Keeva';
      credBody.append(
        renderCredStrip({
          icon: 'lock',
          tone: 'warning',
          title: t('status_locked_title'),
          subtitle: t('web_cred_locked_subtitle'),
        }),
      );
      const actions = document.createElement('div');
      actions.className = 'kl-actions';
      const cancelBtn = document.createElement('button');
      cancelBtn.type = 'button';
      cancelBtn.className = 'kl-action';
      cancelBtn.textContent = t('web_cred_ignore');
      cancelBtn.addEventListener('click', onCredCloseClick);
      const unlockBtn = document.createElement('button');
      unlockBtn.type = 'button';
      unlockBtn.className = 'kl-primary';
      unlockBtn.textContent = t('web_cred_unlock_and_save');
      unlockBtn.addEventListener('click', onCredPrimaryClick);
      actions.append(cancelBtn, unlockBtn);
      credBody.append(actions);
      credBanner.hidden = false;
      return;
    }

    if (status === 'pending') {
      credHeading.textContent = 'Keeva';
      credBody.append(renderCredLoading(t('web_cred_waiting_confirm')));
      const actions = document.createElement('div');
      actions.className = 'kl-actions';
      const cancelBtn = document.createElement('button');
      cancelBtn.type = 'button';
      cancelBtn.className = 'kl-action';
      cancelBtn.textContent = t('cancel');
      cancelBtn.addEventListener('click', onCredCloseClick);
      actions.append(cancelBtn);
      credBody.append(actions);
      credBanner.hidden = false;
      return;
    }

    // status === 'offer'
    const entries = Array.isArray(view.entries) ? view.entries : [];
    const isUpdate = credMode === 'update' && entries.length > 0;
    credHeading.textContent = isUpdate ? t('web_cred_update_heading') : t('web_cred_save_heading');

    const card = document.createElement('div');
    card.className = 'kl-cred-card';

    if (isUpdate) {
      const selected =
        entries.find((e) => e.entryToken === credSelectedToken) || entries[0];
      credSelectedToken = selected.entryToken;
      if (entries.length === 1) {
        const row = document.createElement('div');
        row.className = 'kl-cred-account';
        const avatar = document.createElement('span');
        avatar.className = 'kl-avatar';
        avatar.setAttribute('aria-hidden', 'true');
        avatar.textContent = (Array.from((selected.title || 'K').trim())[0] || 'K').toUpperCase();
        const summary = document.createElement('div');
        summary.className = 'kl-summary';
        const tEl = document.createElement('strong');
        tEl.className = 'kl-title';
        tEl.textContent = selected.title || t('untitled');
        const u = document.createElement('small');
        u.className = 'kl-username';
        u.textContent = selected.username || credUserValue || '';
        summary.append(tEl, u);
        row.append(avatar, summary);
        card.append(row);
      } else {
        const field = document.createElement('label');
        field.className = 'kl-cred-field';
        const label = document.createElement('span');
        label.className = 'kl-cred-label';
        label.textContent = t('web_cred_update_entry_label');
        const select = document.createElement('select');
        select.className = 'kl-cred-select';
        for (const item of entries) {
          const opt = document.createElement('option');
          opt.value = item.entryToken;
          const itemTitle = item.title?.trim() || t('untitled');
          opt.textContent = item.username ? `${itemTitle} (${item.username})` : itemTitle;
          opt.selected = item.entryToken === credSelectedToken;
          select.append(opt);
        }
        select.addEventListener('change', () => {
          credSelectedToken = select.value;
        });
        field.append(label, select);
        card.append(field);
      }
      const hint = document.createElement('div');
      hint.className = 'kl-cred-hint';
      hint.append(makeCredIcon('clock'));
      const hintText = document.createElement('span');
      hintText.textContent = t('web_cred_history_auto_hint');
      hint.append(hintText);
      card.append(hint);
    } else {
      const fieldsWrap = document.createElement('div');
      fieldsWrap.className = 'kl-cred-fields';

      const titleField = document.createElement('label');
      titleField.className = 'kl-cred-field';
      const titleLabel = document.createElement('span');
      titleLabel.className = 'kl-cred-label';
      titleLabel.textContent = t('web_cred_title_label');
      const titleInput = document.createElement('input');
      titleInput.type = 'text';
      titleInput.className = 'kl-cred-input';
      titleInput.value = credTitleValue;
      titleInput.placeholder = formatOriginLabel(view.origin || location.origin);
      titleInput.autocomplete = 'off';
      titleInput.spellcheck = false;
      const onInputEnter = (event) => {
        if (!event.isTrusted || event.isComposing || event.key !== 'Enter') return;
        event.preventDefault();
        onCredPrimaryClick(event);
      };
      titleInput.addEventListener('input', () => {
        credTitleValue = titleInput.value;
      });
      titleInput.addEventListener('keydown', onInputEnter);
      titleField.append(titleLabel, titleInput);

      const userField = document.createElement('label');
      userField.className = 'kl-cred-field';
      const userLabel = document.createElement('span');
      userLabel.className = 'kl-cred-label';
      userLabel.textContent = t('field_username');
      const userInput = document.createElement('input');
      userInput.type = 'text';
      userInput.className = 'kl-cred-input';
      userInput.value = credUserValue;
      userInput.placeholder = t('web_cred_optional_placeholder');
      userInput.autocomplete = 'off';
      userInput.spellcheck = false;
      userInput.addEventListener('input', () => {
        credUserValue = userInput.value;
      });
      userInput.addEventListener('keydown', onInputEnter);
      userField.append(userLabel, userInput);

      fieldsWrap.append(titleField, userField);
      card.append(fieldsWrap);
    }

    const meta = document.createElement('div');
    meta.className = 'kl-cred-meta';
    const pwLen = Number.isInteger(view.passwordLength) && view.passwordLength > 0 ? view.passwordLength : 0;
    const pwInfo = document.createElement('span');
    pwInfo.textContent = pwLen ? t('web_cred_password_len', String(pwLen)) : t('web_cred_password_captured');
    meta.append(pwInfo);
    if (entries.length > 0) {
      const toggleBtn = document.createElement('button');
      toggleBtn.type = 'button';
      toggleBtn.className = 'kl-cred-link';
      toggleBtn.textContent = isUpdate ? t('web_cred_save_as_new') : t('web_cred_update_existing');
      toggleBtn.addEventListener('click', (event) => {
        if (!event.isTrusted || credBusy) return;
        credMode = isUpdate ? 'save' : 'update';
        renderCredBanner();
        const nextFocus = credBody.querySelector?.('input, select') || credBody.querySelector?.('button');
        nextFocus?.focus?.({ preventScroll: true });
      });
      meta.append(toggleBtn);
    }
    card.append(meta);
    credBody.append(card);

    const actions = document.createElement('div');
    actions.className = 'kl-actions';
    const ignoreBtn = document.createElement('button');
    ignoreBtn.type = 'button';
    ignoreBtn.className = 'kl-action';
    ignoreBtn.textContent = t('web_cred_ignore');
    ignoreBtn.addEventListener('click', onCredCloseClick);
    const saveBtn = document.createElement('button');
    saveBtn.type = 'button';
    saveBtn.className = 'kl-primary';
    saveBtn.textContent = isUpdate ? t('web_cred_update_heading') : t('save');
    saveBtn.addEventListener('click', onCredPrimaryClick);
    actions.append(ignoreBtn, saveBtn);
    credBody.append(actions);
    credBanner.hidden = false;
  }

  function applyCredentialPrompt(view) {
    if (disposed || !view || typeof view !== 'object') return;
    const status = view.status;
    if (status === 'saved' || (status === 'error' && view.code !== 'cancelled')) {
      if (!ensureUi()) return;
      if (!host.isConnected) document.documentElement?.append(host);
      credOffer = view;
      credBusy = false;
      renderCredBanner();
      return;
    }
    if (!['offer', 'locked', 'pending'].includes(status)) {
      if (!view.offerId || !credOffer || credOffer.offerId === view.offerId) {
        hideCredBanner();
      }
      return;
    }
    if (!ensureUi()) return;
    if (!host.isConnected) document.documentElement?.append(host);
    clearTimeout(credDismissTimer);
    credDismissTimer = undefined;
    const isNewOffer = !credOffer || credOffer.offerId !== view.offerId;
    credOffer = view;
    credBusy = false;
    if (isNewOffer) {
      const entries = Array.isArray(view.entries) ? view.entries : [];
      credMode = view.action === 'update' && entries.length > 0 ? 'update' : 'save';
      credSelectedToken = view.suggestedEntryToken || entries[0]?.entryToken || '';
      credTitleValue = view.prefillTitle || formatOriginLabel(view.origin || location.origin);
      credUserValue = view.username || '';
    }
    renderCredBanner();
  }

  async function onCredPrimaryClick(event) {
    if (disposed || !event.isTrusted || !credOffer || credBusy) return;
    const current = credOffer;
    credBusy = true;
    renderCredBanner();
    let reply;
    if (current.status === 'locked') {
      reply = await send({ action: 'webCredential', op: 'unlock', offerId: current.offerId });
    } else if (current.status === 'offer') {
      const entries = Array.isArray(current.entries) ? current.entries : [];
      const useExisting = credMode === 'update' && entries.length > 0 && credSelectedToken;
      reply = await send({
        action: 'webCredential',
        op: 'commit',
        offerId: current.offerId,
        ...(current.vaultLocked
          ? {}
          : useExisting
            ? { targetMode: 'existing', entryToken: credSelectedToken }
            : { targetMode: 'newLogin', title: credTitleValue, username: credUserValue }),
      });
      if (reply?.status === 'locked' && !disposed) {
        credOffer = reply;
        renderCredBanner();
        reply = await send({ action: 'webCredential', op: 'unlock', offerId: reply.offerId });
      }
    }
    if (disposed) return;
    if (credOffer?.offerId === current.offerId) credBusy = false;
    if (reply && typeof reply === 'object') applyCredentialPrompt(reply);
  }

  async function dismissCredentialBanner() {
    if (disposed || !credOffer) return;
    const current = credOffer;
    const op = current.status === 'offer' ? 'dismiss' : 'cancel';
    hideCredBanner();
    if (['offer', 'locked', 'pending'].includes(current.status)) {
      await send({ action: 'webCredential', op, offerId: current.offerId });
    }
  }

  function onCredCloseClick(event) {
    if (disposed || !event.isTrusted || !credOffer) return;
    void dismissCredentialBanner();
  }

  async function captureSubmittedGroup(target, { actionLabel = '' } = {}) {
    if (disposed || isOpaqueOrigin() || !target) return;
    const extracted = collectCaptureGroupFor(target, host);
    if (!extracted || !extracted.visibleFields.length) return;
    const snapshotValues = extracted.visibleFields.map((f) => String(f.value || ''));
    const hasPassword = extracted.visibleFields.some((f) => f.type === 'password' && f.value);
    const now = Date.now();
    if (!hasPassword) {
      const hasTextValue = extracted.visibleFields.some(
        (f) => !['checkbox', 'radio', 'hidden'].includes(f.type) && String(f.value || '').trim().length > 0,
      );
      if (!hasTextValue) return;
      if (extracted.owner === lastStageOwner && now - lastStageAt < 500) return;
      lastStageOwner = extracted.owner;
      lastStageAt = now;
      void send({
        action: 'webCredential',
        op: 'stageUsername',
        group: extracted.group,
        values: snapshotValues,
        ...(actionLabel ? { actionLabel } : {}),
      });
      return;
    }
    if (extracted.owner === lastCaptureOwner && now - lastCaptureAt < 500) return;
    lastCaptureOwner = extracted.owner;
    lastCaptureAt = now;
    const view = await send({
      action: 'webCredential',
      op: 'capture',
      group: extracted.group,
      values: snapshotValues,
      ...(extracted.hiddenRawFields?.length
        ? { hiddenFields: extracted.hiddenRawFields, hiddenValues: extracted.hiddenValues }
        : {}),
      ...(actionLabel ? { actionLabel } : {}),
    });
    if (!disposed && view?.status === 'offer' && (!credOffer || credOffer.offerId !== view.offerId)) {
      applyCredentialPrompt(view);
    } else if (view?.status === 'noop' || view?.status === 'cancelled') {
      if (lastCaptureOwner === extracted.owner) lastCaptureOwner = null;
    }
  }

  function onFormSubmit(event) {
    if (disposed || isOpaqueOrigin()) return;
    const target = event.composedPath?.()[0] ?? event.target;
    if (target) void captureSubmittedGroup(target);
  }

  function onDocumentClick(event) {
    if (disposed || !event.isTrusted || isOpaqueOrigin() || event.target === host) return;
    const raw = event.composedPath?.()[0] ?? event.target;
    if (!raw || typeof raw.closest !== 'function') return;
    const selector = ACTION_BUTTON_SEL || SUBMIT_BUTTON_SEL;
    const button = raw.matches?.(selector) ? raw : raw.closest(selector);
    if (!button || isToggleOrResetButton(button) || isNativeFormSubmitButton(button)) return;
    void captureSubmittedGroup(button, { actionLabel: extractActionLabel(button) });
  }

  function onDocumentKeyDown(event) {
    if (disposed || !event.isTrusted || isOpaqueOrigin() || menu || event.key !== 'Enter') return;
    const raw = event.composedPath?.()[0] ?? event.target;
    if (!(raw instanceof HTMLInputElement)) return;
    if (['checkbox', 'radio', 'submit', 'button', 'reset'].includes(raw.type)) return;
    if (raw.form && typeof raw.form.checkValidity === 'function' && !raw.form.checkValidity()) return;
    void captureSubmittedGroup(raw);
  }

  function onPointerDown(event) {
    if (disposed) return;
    if (event.isTrusted && menu && event.target !== host) close();
  }

  function onDocumentLoad(event) {
    if (disposed) return;
    if (qrDom && event.target?.tagName?.toUpperCase?.() === 'IMG') {
      hasMedia = true;
      scheduleQrScan(120);
    }
  }

  function onViewportChange() {
    if (disposed) return;
    if (hasInputs || anchor || selection || qrTarget) schedule(true);
    if (hasMedia || qrTarget) scheduleQrScan(350);
  }

  function onPageHide() {
    if (disposed) return;
    close();
    resetQrState();
    hideCredBanner();
  }

  function onVisibilityChange() {
    if (disposed) return;
    if (document.hidden) close();
    if (hasInputs || anchor || selection || qrTarget) schedule(true);
    if (!document.hidden && (hasMedia || qrTarget)) scheduleQrScan(250);
  }

  function onRuntimeMessage(msg, sender, respond) {
    if (disposed || !chrome.runtime?.id || sender.id !== chrome.runtime.id || sender.tab) return;
    if (msg.action === 'toast') return showToast(msg);
    if (msg.action === 'appearanceChanged') return theme(msg.appearance);
    if (msg.action === 'pairingEnded') return menu?.pairingEnded(msg);
    if (msg.action === 'webTotpStatus') return applyQrStatus(msg.view);
    if (msg.action === 'webCredentialPrompt') return applyCredentialPrompt(msg.view);
    if (msg.action === 'invalidate') {
      close();
      if (!msg.preserveRequestId) {
        resetQrState();
        hideCredBanner();
      }
      return;
    }
    if (msg.action === 'document') return handleDocumentMessage(msg, respond);
  }

  document.addEventListener('pointerdown', onPointerDown, true);
  document.addEventListener('focusin', move, true);
  document.addEventListener('pointerover', move, true);
  document.addEventListener('load', onDocumentLoad, true);
  document.addEventListener('submit', onFormSubmit, true);
  document.addEventListener('click', onDocumentClick, true);
  document.addEventListener('keydown', onDocumentKeyDown, true);
  window.addEventListener('scroll', onViewportChange, true);
  window.addEventListener('resize', onViewportChange);
  window.addEventListener('pagehide', onPageHide);
  document.addEventListener('visibilitychange', onVisibilityChange);
  observer = new MutationObserver((records) => {
    if (disposed) return;
    const formRelevant = records.some((record) =>
      isRelevantMutation(record, {
        host,
        anchor,
        selectionField: selection?.field,
        hasInputs: hasInputs || Boolean(anchor) || Boolean(selection),
      }),
    );
    if (formRelevant) {
      formClassifier.invalidate();
      schedule(false, true);
    }
    if (qrDom) {
      const qrRelevant = hasMedia || qrTarget
        ? records.some((record) => qrDom.isRelevantQrMutation(record, { host, qrTarget }))
        : records.some((record) => record.type === 'childList' && qrDom.isRelevantQrMutation(record, { host, qrTarget: null }));
      if (qrRelevant) {
        hasMedia = true;
        scheduleQrScan(250);
      }
    }
  });
  observer.observe(document.documentElement, {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: [...RELEVANT_ATTRS, 'src', 'srcset', 'width', 'height', 'viewBox'],
  });
  try {
    chrome.runtime.onMessage.addListener(onRuntimeMessage);
  } catch (error) {
    if (isContextInvalidated(error)) {
      dispose();
      return;
    }
    throw error;
  }
  if (!disposed && hasInputs) {
    ensureUi();
    void place();
  }
  if (!disposed && hasMedia) scheduleQrScan(250);
  if (!disposed && window === window.top && !isOpaqueOrigin()) {
    void send({ action: 'webCredential', op: 'queryOffer' }).then((view) => {
      if (!disposed && view && ['offer', 'locked', 'pending'].includes(view.status)) {
        applyCredentialPrompt(view);
      }
    });
  }
})();
