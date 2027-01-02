(() => {
  'use strict';
  const t = (key, subs) => globalThis.KeevaI18n?.t(key, subs) ?? (globalThis.chrome?.i18n?.getMessage?.(key, subs) || key);
  const defaultAppearance = {
    colorStyle: ['ocean', 'violet', 'emerald', 'terracotta', 'amber', 'berry'],
    appearanceMode: ['system', 'light', 'dark'],
    iconPack: ['mingcute', 'solar', 'phosphor', 'hugeicons'],
    surfaceMaterial: ['liquid', 'standard'],
  };

  function applyAppearance(element, appearance = {}) {
    const pick = (key) => {
      const assetChoices = globalThis.KeevaAssets?.appearance?.[key];
      const choices = Array.isArray(assetChoices) && assetChoices.length ? assetChoices : defaultAppearance[key];
      return choices.includes(appearance?.[key]) ? appearance[key] : choices[0];
    };
    element.dataset.klColor = pick('colorStyle');
    element.dataset.klTheme = pick('appearanceMode');
    element.dataset.klIcons = pick('iconPack');
    element.dataset.klMaterial = pick('surfaceMaterial');
  }

  function disableButtons(node) {
    if (!node) return;
    if ((node.tagName || node.tag || '').toLowerCase() === 'button') node.setAttribute('aria-disabled', 'true');
    for (const child of node.children || []) disableButtons(child);
  }

  class MenuController {
    constructor(container, options) {
      this.views = globalThis.KeevaUIViews;
      this.doc = container.ownerDocument;
      this.options = options;
      this.priorFocus = container.getRootNode().activeElement;
      this.origin = options.origin;
      this.fieldSet = options.fieldSet;
      this.version = 0;
      this.scene = 0;
      this.disposed = false;
      this.busy = false;
      this.intent = 'fill';
      this.search = '';
      this.editing = false;
      this.relayCard = true;
      this.pageCanWebTotp = true;
      this.selectedEntry = null;
      this.idOpen = false;
      this.clientId = null;
      this.clientIdLoading = false;
      this.copyTimer = undefined;
      this.dom = this.views.buildPanelShell(this.doc, container, options, {
        applyAppearance,
        onClose: () => { if (!this.disposed) this.closeMenu(); },
        onSearch: (event) => this.changeSearch(event),
        onClearSearch: () => {
          this.dom.input.value = '';
          this.changeSearch({ isTrusted: true });
          this.views.focusElement(this.dom.input);
        },
        onToggleId: typeof options.getClientId === 'function' ? () => this.toggleClientId() : null,
        onCopyId: typeof options.getClientId === 'function' ? () => this.copyClientId() : null,
        isDisposed: () => this.disposed,
      });
    }

    button(label, action, className = 'kl-action') {
      const el = this.doc.createElement('button');
      el.className = className;
      if (typeof label === 'string') el.textContent = label;
      const active = this.scene;
      el.type = 'button';
      el.addEventListener('click', (event) => {
        if (event.isTrusted && !this.disposed && !this.busy && active === this.scene) action();
      });
      return el;
    }

    canWebTotp() {
      return this.options.surface === 'popup' && Boolean(this.options.webTotp);
    }

    clearBody() {
      this.dom.body.replaceChildren();
    }

    showWaiting(op, params) {
      disableButtons(this.dom.body);
      const text = this.views.resolveWaitingText(op, this.displayedStatus, params);
      this.views.appendWaiting(this.doc, this.dom.body, text);
    }

    changeSearch(event) {
      if (!event.isTrusted || this.disposed || this.displayedStatus !== 'ready' || (this.busy && !this.editing)) return;
      this.search = this.dom.input.value;
      this.relayCard = false;
      this.editing = true;
      this.version++;
      this.scene++;
      clearTimeout(this.timer);
      this.dom.results.replaceChildren();
      this.views.updateClearSearch(this.dom);
      if (event.isComposing) return;
      if (this.search) this.views.appendWaiting(this.doc, this.dom.results, t('searching'));
      if (this.search) this.timer = setTimeout(() => this.query(this.intent), 250);
      else this.query(this.intent);
    }

    query(nextIntent) {
      this.intent = nextIntent;
      return this.request('query', this.search ? { intent: this.intent, search: this.search } : { intent: this.intent });
    }

    async request(op, params) {
      if (op === 'retry') {
        this.intent = 'fill';
        this.search = '';
        this.relayCard = true;
      }
      if (op === 'webTotp') this.render({ status: 'webTotpUploading' });
      else if (op === 'unlockWebTotp') this.render({ status: 'webTotpUnlocking' });
      const pending = ++this.version;
      this.busy = op !== 'webTotp' && op !== 'unlockWebTotp';
      this.dom.panel.setAttribute('aria-busy', 'true');
      if (this.busy && op !== 'query') disableButtons(this.dom.body);
      if (op === 'unlock' || op === 'retry' || op === 'signPasskey') this.showWaiting(op, params);
      let next;
      try { next = await this.options[op](params); }
      catch { next = { status: 'offline' }; }
      if (pending === this.version && !this.disposed) {
        if (op === 'cancelPairing' && next?.status === 'offline') next = { ...next, pairingId: params.pairingId };
        this.render(next);
      }
    }

    closeMenu() {
      if (this.priorFocus?.isConnected) this.views.focusElement(this.priorFocus);
      this.options.close();
    }

    show(view) {
      this.selectedEntry = null;
      this.intent = 'fill';
      this.search = '';
      this.editing = false;
      this.relayCard = true;
      this.render(view);
    }

    pairingEnded(result) {
      this.lastPairingResult = result;
      if (this.pendingPairingId === result.pairingId) this.show(result);
    }

    async toggleClientId() {
      if (this.disposed || !this.dom.idBar || !this.dom.infoBtn) return;
      this.idOpen = !this.idOpen;
      this.dom.idBar.hidden = !this.idOpen;
      this.dom.infoBtn.setAttribute('aria-expanded', String(this.idOpen));
      if (!this.idOpen) {
        this.dom.idCopy.disabled = true;
        return;
      }
      if (this.clientId) {
        this.dom.idCode.textContent = this.clientId;
        this.dom.idCopy.hidden = this.dom.idCopy.disabled = false;
        return;
      }
      if (this.clientIdLoading) return;
      this.clientIdLoading = true;
      this.dom.idCode.textContent = '…';
      this.dom.idCopy.hidden = this.dom.idCopy.disabled = true;
      try {
        const value = await this.options.getClientId();
        if (this.disposed) return;
        this.clientId = typeof value === 'string' && value.trim() ? value.trim() : null;
        this.dom.idCode.textContent = this.clientId || t('id_unavailable');
        this.dom.idCopy.hidden = this.dom.idCopy.disabled = !this.clientId;
      } catch {
        if (this.disposed) return;
        this.dom.idCode.textContent = t('id_unavailable');
        this.dom.idCopy.hidden = this.dom.idCopy.disabled = true;
      } finally {
        this.clientIdLoading = false;
      }
    }

    async copyClientId() {
      if (this.disposed || !this.clientId || !this.dom.idCopy) return;
      const writeText = globalThis.navigator?.clipboard?.writeText;
      if (typeof writeText !== 'function') return;
      try {
        await writeText.call(globalThis.navigator.clipboard, this.clientId);
        if (this.disposed) return;
        this.dom.idCopy.textContent = t('action_copied');
        clearTimeout(this.copyTimer);
        this.copyTimer = setTimeout(() => {
          if (!this.disposed && this.dom.idCopy) this.dom.idCopy.textContent = t('action_copy');
        }, 1600);
      } catch {
        /* Clipboard unavailable on non-secure origins. */
      }
    }

    destroy() {
      this.selectedEntry = null;
      this.disposed = true;
      this.version++;
      clearTimeout(this.timer);
      clearTimeout(this.copyTimer);
      this.dom.input.value = '';
      this.dom.results.replaceChildren();
      this.clearBody();
      this.dom.panel.remove();
    }

    showCard(entry, view) {
      this.scene++;
      this.displayedStatus = 'card';
      this.relayCard = false;
      this.clearBody();
      this.selectedEntry = entry;
      this.dom.heading.textContent = this.views.resolveHeading('card', this.intent, this.fieldSet);
      const fill = this.views.renderCardView(this, entry, view);
      this.views.focusElement(fill);
    }

    renderBody(view, keepSearch) {
      if (view?.status === 'ready') {
        return this.views.renderReadyView(this, view, {
          fieldSet: this.fieldSet, intent: this.intent, search: this.search, keepSearch, relayCard: this.relayCard,
        });
      }
      if (view?.status === 'confirmation') return this.views.renderConfirmationView(this, view);
      const webTotpSpec = view ? this.views.resolveWebTotpSpec(view, this.canWebTotp()) : null;
      return webTotpSpec
        ? this.views.renderWebTotpView(this, webTotpSpec)
        : this.views.renderStatusView(this, view, this.pendingPairingId);
    }

    render(rawView) {
      if (this.disposed) return;
      this.pendingPairingId = rawView?.status === 'pairing' ? rawView.pairingId : undefined;
      let view = rawView;
      if (this.pendingPairingId && this.lastPairingResult?.pairingId === this.pendingPairingId) {
        view = { ...rawView, status: this.lastPairingResult.status };
        this.pendingPairingId = undefined;
      }
      this.version++;
      this.scene++;
      this.busy = false;
      this.dom.panel.setAttribute('aria-busy', 'false');
      clearTimeout(this.timer);
      const keepSearch = this.editing && this.displayedStatus === 'ready' && view?.status === 'ready';
      this.editing = false;
      this.displayedStatus = view?.status;
      if (!keepSearch) this.clearBody();
      if (view?.status !== 'ready') {
        this.dom.results.replaceChildren();
        this.dom.input.value = '';
        this.search = '';
      }
      if (view?.webTotpErrors) this.views.configure?.(view.webTotpErrors);
      if (view?.appearance) applyAppearance(this.dom.theme, view.appearance);
      if (view?.canWebTotp !== undefined) this.pageCanWebTotp = view.canWebTotp === true;
      if (view?.status === 'confirmation') this.intent = view.intent;
      if (view?.origin !== undefined) this.origin = view.origin;
      if (view?.fieldSet !== undefined) this.fieldSet = view.fieldSet;
      this.dom.heading.textContent = this.views.resolveHeading(view?.status, this.intent, this.fieldSet);
      this.dom.source.textContent = this.origin || '';
      const first = this.renderBody(view, keepSearch);
      if (first === null) return;
      if (!keepSearch) this.views.focusElement(first);
    }
  }

  function mount(container, options) {
    const controller = new MenuController(container, options);
    return {
      show: (view) => controller.show(view),
      destroy: () => controller.destroy(),
      pairingEnded: (result) => controller.pairingEnded(result),
    };
  }
  globalThis.KeevaUI = Object.freeze({ mount, applyAppearance });
})();
