(() => {
  'use strict';
  const t = (key, subs) => globalThis.KeevaI18n?.t(key, subs) ?? (globalThis.chrome?.i18n?.getMessage?.(key, subs) || key);
  const fieldNameKeys = {
    username: 'field_username',
    password: 'field_password',
    usernamePassword: 'field_username_password',
    totp: 'field_totp',
  };
  const matchLabelKeys = {
    host: 'match_host',
    site: 'match_site',
    manual: 'match_manual',
  };
  let configuredWebTotpErrors = {};
  function configure(webTotpErrors) {
    if (webTotpErrors && typeof webTotpErrors === 'object') {
      configuredWebTotpErrors = webTotpErrors;
    }
  }
  const webTotpErrorKeys = Object.freeze({
    readbackUncertain: Object.freeze({ title: 'web_totp_err_readback_uncertain_title', text: 'web_totp_err_readback_uncertain_text' }),
    readOnly: Object.freeze({ title: 'web_totp_err_save_failed_title', text: 'web_totp_err_read_only_text' }),
    draftActive: Object.freeze({ title: 'web_totp_err_save_failed_title', text: 'web_totp_err_draft_active_text' }),
    saveBlocked: Object.freeze({ title: 'web_totp_err_save_failed_title', text: 'web_totp_err_save_blocked_text' }),
    saveFailed: Object.freeze({ title: 'web_totp_err_save_failed_title', text: 'web_totp_err_save_failed_text' }),
    busy: Object.freeze({ title: 'status_busy_title', text: 'web_totp_err_busy_text' }),
    cancelled: Object.freeze({ title: 'web_totp_err_cancelled_title', text: '' }),
    denied: Object.freeze({ title: 'web_totp_err_bind_failed_title', text: 'web_totp_err_denied_text' }),
    unsupported: Object.freeze({ title: 'web_totp_err_bind_failed_title', text: 'web_totp_err_unsupported_text' }),
    timeout: Object.freeze({ title: 'web_totp_err_bind_failed_title', text: 'web_totp_err_timeout_text' }),
    unavailable: Object.freeze({ title: 'web_totp_err_bind_failed_title', text: 'web_totp_err_unavailable_text' }),
    noQrFound: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_no_qr_found_text' }),
    notOtpAuth: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_not_otp_auth_text' }),
    unsupportedHotp: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_unsupported_hotp_text' }),
    multipleQrCodes: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_multiple_qr_codes_text' }),
    invalidConfig: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_invalid_config_text' }),
    tooLarge: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_too_large_text' }),
    invalidImage: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_unreadable_image_text' }),
    invalidUpload: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_unreadable_image_text' }),
    unsupportedFormat: Object.freeze({ title: 'web_totp_err_qr_failed_title', text: 'web_totp_err_unreadable_image_text' }),
  });
  const webCredentialErrorKeys = Object.freeze({
    readbackUncertain: Object.freeze({ title: 'web_cred_err_readback_uncertain_title', text: 'web_cred_err_readback_uncertain_text' }),
    readOnly: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_read_only_text' }),
    draftActive: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_draft_active_text' }),
    saveBlocked: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_save_blocked_text' }),
    saveFailed: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_save_failed_text' }),
    busy: Object.freeze({ title: 'status_busy_title', text: 'web_cred_err_busy_text' }),
    cancelled: Object.freeze({ title: 'web_cred_err_cancelled_title', text: '' }),
    denied: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_denied_text' }),
    unsupported: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_unsupported_text' }),
    timeout: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_timeout_text' }),
    unavailable: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_unavailable_text' }),
    invalidCredential: Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_cred_err_invalid_text' }),
  });
  const defaultWebCredentialErrorKeys = Object.freeze({ title: 'web_cred_err_save_failed_title', text: 'web_totp_err_default_text' });
  const defaultWebTotpErrorKeys = Object.freeze({ title: 'web_totp_err_bind_failed_title', text: 'web_totp_err_default_text' });
  const webTotpToastStatuses = new Set([
    'webTotpLocked', 'offline', 'appNotRunning', 'serviceDisabled',
    'hostMissing', 'unpaired', 'revoked', 'hostChanged', 'cancelled',
  ]);
  const webTotpSpecKeys = {
    webTotpUploading: { title: 'waiting_scanning_qr', busy: true, buttons: [['cancel_scan', 'cancelWebTotp']] },
    webTotpUnlocking: { title: 'waiting_unlock', busy: true, buttons: [['cancel', 'cancelWebTotp']] },
    webTotpPending: { title: 'web_totp_pending_title', icon: 'qr', buttons: [['cancel', 'cancelWebTotp']] },
    webTotpLocked: {
      title: 'status_locked_title',
      text: 'web_totp_locked_text',
      tone: 'warning', icon: 'lock',
      buttons: [
        ['unlock_keeva', 'unlockWebTotp', 'kl-primary'],
        ['open_keeva', 'unlockWebTotp', { openWindow: true }],
        ['cancel', 'cancelWebTotp'],
      ],
    },
  };
  function extensionBrowserLabel() {
    try {
      if (globalThis.chrome?.runtime?.getURL?.('').startsWith('moz-extension://')) return 'Firefox';
    } catch {}
    if (/\bEdg\//i.test(globalThis.navigator?.userAgent || '')) return 'Edge';
    return 'Chrome';
  }
  const browserLabel = extensionBrowserLabel();
  const statusSpecKeys = {
    appNotRunning: {
      title: 'status_app_not_running_title', tone: 'info', icon: 'power',
      buttons: [['launch_keeva', 'retry', { pair: true, launch: true }, 'kl-primary']],
    },
    serviceDisabled: {
      title: 'status_service_disabled_title', text: 'status_service_disabled_text',
      tone: 'warning', icon: 'warning',
      buttons: [
        ['open_keeva', 'retry', { pair: true, launch: true }, 'kl-primary'],
        ['retry', 'retry', { pair: true }],
      ],
    },
    hostMissing: {
      title: 'status_host_missing_title', text: 'status_host_missing_text',
      tone: 'warning', icon: 'warning',
      buttons: [['retry', 'retry', { pair: true }]],
    },
    unpaired: {
      title: 'status_unpaired_title',
      titleSubs: browserLabel,
      tone: 'warning', icon: 'link',
      text: 'status_unpaired_text',
      button: ['connect_keeva', 'retry', { pair: true }, 'kl-primary'],
    },
    paired: { title: 'status_paired_title', titleSubs: browserLabel, tone: 'success', icon: 'check', button: ['view_accounts', 'retry', undefined, 'kl-primary'] },
    locked: {
      title: 'status_locked_title',
      tone: 'warning',
      icon: 'lock',
      buttons: [
        ['unlock_keeva', 'unlock', undefined, 'kl-primary'],
        ['open_keeva', 'unlock', { openWindow: true }],
      ],
    },
    revoked: {
      title: 'status_revoked_title',
      tone: 'warning', icon: 'link',
      text: 'status_revoked_text',
      button: ['reconnect', 'retry', { pair: true }, 'kl-primary'],
    },
    hostChanged: {
      title: 'status_host_changed_title',
      text: 'status_host_changed_text',
      tone: 'warning', icon: 'shieldAlert',
      button: ['reset_and_repair', 'retry', { pair: true, resetHost: true }, 'kl-danger'],
    },
    busy: { title: 'status_busy_title', icon: 'clock', button: ['retry', 'retry'] },
    denied: { title: 'status_denied_title', text: 'status_denied_text', tone: 'error', icon: 'shieldAlert' },
    classifierUnavailable: {
      title: 'status_classifier_unavailable_title',
      text: 'status_classifier_unavailable_text',
      tone: 'error',
      icon: 'error',
      button: ['retry', 'retry'],
    },
    reloadRequired: {
      title: 'status_reload_required_title',
      text: 'status_reload_required_text',
      tone: 'warning',
      icon: 'warning',
    },
    cancelled: {
      title: 'status_cancelled_title',
      text: 'status_cancelled_text',
      tone: 'info',
      icon: 'clock',
      button: ['action_reload', 'retry', undefined, 'kl-primary'],
    },
    copied: { title: 'status_copied_title', text: 'status_copied_text', tone: 'success', icon: 'check' },
    filled: { title: 'status_filled_title', tone: 'success', icon: 'check' },
  };
  const fallbackStatusSpecKeys = { title: 'status_fallback_title', text: 'status_fallback_text', tone: 'warning', icon: 'warning' };

  function localizeSpec(spec) {
    if (!spec) return null;
    const out = { ...spec, title: t(spec.title, spec.titleSubs) };
    if (spec.text !== undefined) out.text = spec.text ? t(spec.text) : '';
    if (spec.buttons) out.buttons = spec.buttons.map(([labelKey, ...rest]) => [t(labelKey), ...rest]);
    if (spec.button) out.button = [t(spec.button[0]), ...spec.button.slice(1)];
    return out;
  }

  function createNode(doc, tag, className, text) {
    const el = doc.createElement(tag);
    el.className = className;
    if (typeof text === 'string') el.textContent = text;
    return el;
  }

  function focusElement(el) {
    el?.focus({ preventScroll: true });
  }

  const iconPaths = {
    power: 'M12 3v9M6.8 6.8a8 8 0 1 0 10.4 0',
    close: 'M6 6l12 12M18 6L6 18',
    search: 'M21 21l-5-5M18 10a8 8 0 1 1-16 0 8 8 0 0 1 16 0',
    key: 'M14 8a5 5 0 1 1-4 8l-5 5H2v-3l5-5a5 5 0 0 1 7-5Z',
    lock: 'M7 10V7a5 5 0 0 1 10 0v3M5 10h14v11H5z',
    check: 'M5 12l4 4L19 6',
    warning: 'M12 3L2 21h20L12 3ZM12 9v5M12 17h.01',
    error: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18ZM12 7v6M12 17h.01',
    info: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18ZM12 11v6M12 7.5h.01',
    exclamation: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18ZM12 8v5M12 16.5h.01',
    clock: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18ZM12 7v5l3 2',
    qr: 'M3 3h6v6H3zM15 3h6v6h-6zM3 15h6v6H3zM15 15h3v3h3v3h-6z',
    globeOff: 'M2 2l20 20M12 3a9 9 0 0 1 8.48 12M5.64 5.64A9 9 0 0 0 18.36 18.36M3 12h6M15 12h6M12 3c2.2 2.4 3.4 5.6 3.5 9M8.5 12c.1 3.4 1.3 6.6 3.5 9',
    link: 'M10 13a5 5 0 0 0 7.07 0l2.83-2.83a5 5 0 0 0-7.07-7.07L11 4.93M14 11a5 5 0 0 0-7.07 0L4.1 13.83a5 5 0 0 0 7.07 7.07L13 19.07',
    shieldAlert: 'M12 3l7 3v5c0 5-3.2 8.7-7 10-3.8-1.3-7-5-7-10V6l7-3ZM12 8v5M12 16h.01',
    fingerprint: 'M12 11a2 2 0 0 1 2 2c0 2.5-.8 4.8-2 6.5M8.5 13a3.5 3.5 0 0 1 7 0c0 3.2-.9 6-2.5 8M6 12a6 6 0 0 1 12 0c0 1.4-.2 2.8-.6 4M12 3a9 9 0 0 0-8.5 6M19 8.5A9 9 0 0 0 12 3',
  };

  function createIcon(doc, name) {
    const node = tag => doc.createElementNS
      ? doc.createElementNS('http://www.w3.org/2000/svg', tag)
      : doc.createElement(tag);
    const svg = node('svg');
    svg.setAttribute('class', 'kl-icon');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('aria-hidden', 'true');
    svg.setAttribute('fill', 'none');
    svg.setAttribute('stroke', 'currentColor');
    svg.setAttribute('stroke-width', '1.75');
    svg.setAttribute('stroke-linecap', 'round');
    svg.setAttribute('stroke-linejoin', 'round');
    const path = node('path');
    path.setAttribute('d', iconPaths[name] || iconPaths.lock);
    svg.append(path);
    return svg;
  }

  function appendNotice(doc, body, title, text, { tone = 'info', icon = 'lock' } = {}) {
    const box = createNode(doc, 'div', 'kl-notice');
    box.dataset.tone = tone;
    box.setAttribute('role', 'status');
    const mark = createNode(doc, 'span', 'kl-state-icon');
    mark.append(createIcon(doc, icon));
    box.append(mark, createNode(doc, 'strong', 'kl-state-title', title));
    if (text) box.append(createNode(doc, 'p', 'kl-description', text));
    body.append(box);
  }

  function appendActions(doc, body, ...items) {
    const row = createNode(doc, 'div', 'kl-actions');
    row.append(...items);
    body.append(row);
    return row;
  }

  function resolveWaitingText(op, status, params) {
    if (op === 'signPasskey') return t('waiting_verifying');
    if (op === 'unlock') return params?.openWindow ? t('waiting_open_keeva') : t('waiting_unlock');
    if (params?.launch) return status === 'serviceDisabled' ? t('waiting_open_keeva') : t('waiting_launch_keeva');
    if (params?.pair) return t('waiting_connect_keeva');
    if (status === 'paired') return t('waiting_accounts');
    return t('waiting_retry');
  }

  function appendWaiting(doc, body, text) {
    const row = createNode(doc, 'div', 'kl-loading');
    row.setAttribute('role', 'status');
    const spinner = createNode(doc, 'span', 'kl-spinner');
    spinner.setAttribute('aria-hidden', 'true');
    row.append(spinner, createNode(doc, 'span', 'kl-loading-text', text));
    body.append(row);
    return row;
  }

  function handlePanelKeydown(event, panel, onClose) {
    if (!event.isTrusted) return;
    event.stopPropagation();
    if (event.key === 'Escape') {
      event.preventDefault();
      onClose();
    } else if (['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(event.key)) {
      const candidates = [...panel.querySelectorAll('button.kl-candidate')]
        .filter(el => el.className?.split(' ').includes('kl-candidate') && !el.disabled);
      if (!candidates.length) return;
      const active = panel.getRootNode().activeElement;
      const isInput = (active?.tagName || active?.tag || '').toLowerCase() === 'input';
      if (isInput && event.key !== 'ArrowDown') return;
      const index = candidates.indexOf(active);
      if (index === 0 && event.key === 'ArrowUp') {
        const input = [...panel.querySelectorAll('input:not(:disabled)')]
          .find(el => (el.tagName || el.tag || '').toLowerCase() === 'input' && !el.disabled);
        if (input) {
          event.preventDefault();
          focusElement(input);
          return;
        }
      }
      const next = event.key === 'Home' ? 0 : event.key === 'End' ? candidates.length - 1
        : index < 0 ? (event.key === 'ArrowUp' ? candidates.length - 1 : 0)
        : (index + (event.key === 'ArrowDown' ? 1 : -1) + candidates.length) % candidates.length;
      event.preventDefault();
      focusElement(candidates[next]);
    } else if (event.key === 'Tab') {
      const controls = [...panel.querySelectorAll('button:not(:disabled), input:not(:disabled)')]
        .filter(el => !el.hidden && !el.closest?.('[hidden]'));
      if (!controls.length) {
        event.preventDefault();
        return;
      }
      const active = panel.getRootNode().activeElement;
      if (active === (event.shiftKey ? controls[0] : controls.at(-1))) {
        event.preventDefault();
        focusElement(event.shiftKey ? controls.at(-1) : controls[0]);
      }
    }
  }

  function buildPanelShell(doc, container, options, handlers) {
    const panel = createNode(doc, 'section', 'kl-panel');
    panel.tabIndex = -1;
    const theme = container.closest?.('[data-kl-theme]') || panel;
    if (options.appearance || theme === panel) handlers.applyAppearance(theme, options.appearance);
    panel.setAttribute('role', 'dialog');
    panel.setAttribute('aria-label', t('app_autofill'));
    const heading = createNode(doc, 'strong', 'kl-heading');
    const source = createNode(doc, 'bdi', 'kl-origin');
    source.dir = 'ltr';
    const brand = createNode(doc, 'img', 'kl-brand');
    brand.src = globalThis.KeevaAssets?.brandUrl || 'brand.png';
    brand.alt = '';
    const labels = createNode(doc, 'div', 'kl-labels');
    labels.append(heading, source);
    const close = createNode(doc, 'button', 'kl-close');
    close.append(createIcon(doc, 'close'));
    close.type = 'button';
    close.setAttribute('aria-label', t('close_menu'));
    close.addEventListener('click', (event) => { if (event.isTrusted) handlers.onClose(); });
    let infoBtn = null;
    let idBar = null;
    let idCode = null;
    let idCopy = null;
    if (handlers.onToggleId) {
      infoBtn = createNode(doc, 'button', 'kl-info-btn');
      infoBtn.append(createIcon(doc, 'info'));
      infoBtn.type = 'button';
      infoBtn.setAttribute('aria-label', t('id_view_label'));
      infoBtn.setAttribute('title', t('id_view_label'));
      infoBtn.setAttribute('aria-expanded', 'false');
      infoBtn.setAttribute('aria-controls', 'kl-id-bar');
      infoBtn.addEventListener('click', (event) => {
        if (event.isTrusted && !handlers.isDisposed()) handlers.onToggleId();
      });
      idBar = createNode(doc, 'div', 'kl-id-bar');
      idBar.id = 'kl-id-bar';
      idBar.hidden = true;
      idBar.setAttribute('role', 'region');
      idBar.setAttribute('aria-label', t('id_region_label'));
      const idBrowser = createNode(doc, 'span', 'kl-id-browser', browserLabel);
      idCode = createNode(doc, 'code', 'kl-id-code', '…');
      idCode.dir = 'ltr';
      idCopy = createNode(doc, 'button', 'kl-id-copy', t('action_copy'));
      idCopy.type = 'button';
      idCopy.hidden = idCopy.disabled = true;
      idCopy.addEventListener('click', (event) => {
        if (event.isTrusted && !handlers.isDisposed()) handlers.onCopyId?.();
      });
      idBar.append(idBrowser, idCode, idCopy);
    }
    const header = createNode(doc, 'header', 'kl-header');
    if (options.surface === 'popup') {
      if (infoBtn) header.append(brand, labels, infoBtn);
      else header.append(brand, labels);
    } else {
      if (infoBtn) header.append(brand, labels, infoBtn, close);
      else header.append(brand, labels, close);
    }
    const body = createNode(doc, 'div', 'kl-body');
    if (idBar) panel.append(header, idBar, body);
    else panel.append(header, body);
    container.append(panel);
    panel.addEventListener('keydown', (event) => {
      if (!handlers.isDisposed()) handlePanelKeydown(event, panel, handlers.onClose);
    });
    const input = createNode(doc, 'input', 'kl-search');
    input.type = 'search';
    input.placeholder = t('search_placeholder');
    input.setAttribute('aria-label', input.placeholder);
    input.autocomplete = 'off';
    input.spellcheck = false;
    input.addEventListener('input', handlers.onSearch);
    input.addEventListener('compositionend', handlers.onSearch);
    const searchBox = createNode(doc, 'div', 'kl-search-box');
    const searchIcon = createNode(doc, 'span', 'kl-search-icon');
    searchIcon.append(createIcon(doc, 'search'));
    const clearSearch = createNode(doc, 'button', 'kl-search-clear');
    clearSearch.type = 'button';
    clearSearch.setAttribute('aria-label', t('clear_search'));
    clearSearch.append(createIcon(doc, 'close'));
    clearSearch.hidden = clearSearch.disabled = true;
    clearSearch.addEventListener('click', event => { if (event.isTrusted && !handlers.isDisposed()) handlers.onClearSearch(); });
    searchBox.append(searchIcon, input, clearSearch);
    const results = createNode(doc, 'div', 'kl-results');
    results.setAttribute('aria-live', 'polite');
    return { panel, theme, heading, source, close, infoBtn, idBar, idCode, idCopy, body, input, searchBox, clearSearch, results };
  }

  function updateClearSearch({ input, clearSearch }) {
    clearSearch.hidden = clearSearch.disabled = !input.value;
    if (input.value) clearSearch.removeAttribute?.('aria-disabled');
  }

  function buildCandidateRow(doc, entry, buttonEl) {
    const rawTitle = entry.title?.trim() || '';
    const displayTitle = rawTitle || t('untitled');
    const avatar = createNode(doc, 'span', 'kl-avatar', (Array.from(rawTitle)[0] || 'K').toUpperCase());
    avatar.setAttribute('aria-hidden', 'true');
    const summary = createNode(doc, 'span', 'kl-summary');
    summary.append(
      createNode(doc, 'strong', 'kl-title', displayTitle),
      createNode(doc, 'small', 'kl-username', entry.username),
    );
    buttonEl.append(avatar, summary);
    return buttonEl;
  }

  function resolveHeading(status, intent, fieldSet) {
    if (status?.startsWith('webTotp')) return t('heading_web_totp');
    if (!['ready', 'card', 'confirmation'].includes(status)) return 'Keeva';
    if (intent === 'copyTotp') return t('heading_copy_totp');
    return fieldNameKeys[fieldSet] ? t('fill_field', t(fieldNameKeys[fieldSet])) : 'Keeva';
  }

  function resolveWebTotpSpec(view, canRetry) {
    if (webTotpSpecKeys[view.status]) return localizeSpec(webTotpSpecKeys[view.status]);
    if (view.status === 'webTotpSaved') {
      return {
        title: view.filled ? t('web_totp_saved_filled_title') : t('web_totp_saved_title'),
        tone: 'success', icon: 'check',
        text: view.filled ? undefined : t('web_totp_saved_text'),
        buttons: [[t('done'), 'close', 'kl-primary']],
      };
    }
    if (view.status !== 'webTotpError') return null;
    if (view.code === 'cancelled') {
      return { title: t(webTotpErrorKeys.cancelled.title), tone: 'info', icon: 'close', buttons: [[t('close'), 'close', 'kl-primary']] };
    }
    const meta = view.errorSpec ||
      (Object.hasOwn(configuredWebTotpErrors, view.code) ? configuredWebTotpErrors[view.code] : null);
    const copyKeys = Object.hasOwn(webTotpErrorKeys, view.code)
      ? webTotpErrorKeys[view.code]
      : defaultWebTotpErrorKeys;
    const buttons = [[t('cancel'), 'cancelWebTotp']];
    if (meta?.retry && canRetry) buttons.push([t('rescan'), 'webTotp', 'kl-primary']);
    return {
      title: t(copyKeys.title),
      tone: meta?.tone || 'error',
      icon: 'error',
      text: copyKeys.text ? t(copyKeys.text) : '',
      buttons,
    };
  }

  function resolveWebTotpToast(view) {
    const status = view?.status;
    if (!status) return undefined;
    if (status === 'webTotpError' || status === 'webTotpSaved' || status === 'webTotpLocked') {
      const spec = resolveWebTotpSpec(view, false);
      return spec ? { title: spec.title, text: spec.text || '', tone: spec.tone || 'info' } : undefined;
    }
    if (!webTotpToastStatuses.has(status)) return undefined;
    const spec = resolveStatusSpec(view, undefined, null);
    return { title: spec.title, text: spec.text || '', tone: spec.tone || 'info' };
  }

  function resolveWebCredentialToast(view) {
    if (!view?.status) return undefined;
    if (view.status === 'saved') {
      return {
        title: view.mode === 'updated' ? t('web_cred_updated_title') : t('web_cred_saved_title'),
        text: '',
        tone: 'success',
      };
    }
    if (view.status === 'error') {
      if (view.code === 'cancelled') return undefined;
      const copyKeys = Object.hasOwn(webCredentialErrorKeys, view.code)
        ? webCredentialErrorKeys[view.code]
        : defaultWebCredentialErrorKeys;
      return {
        title: t(copyKeys.title),
        text: copyKeys.text ? t(copyKeys.text) : '',
        tone: view.errorSpec?.tone || 'error',
      };
    }
    return undefined;
  }

  function resolveStatusSpec(view, pendingPairingId, host) {
    if (view?.status === 'unsupported') {
      return host.canWebTotp() && host.pageCanWebTotp
        ? { title: t('status_unsupported_no_form_title'), tone: 'info', icon: 'globeOff' }
        : { title: t('status_unsupported_page_title'), text: t('status_unsupported_page_text'), tone: 'info', icon: 'globeOff' };
    }
    if (view?.status === 'pairing') {
      return {
        title: t('status_pairing_title'),
        icon: 'link',
        button: pendingPairingId ? [t('cancel_pairing'), 'cancelPairing', { pairingId: view.pairingId }] : undefined,
      };
    }
    if (view?.status === 'offline') {
      return {
        title: view.pairingId ? t('status_offline_pairing_title') : t('status_offline_title'),
        text: view.pairingId ? undefined : t('status_offline_text'),
        tone: 'error', icon: 'error',
        button: [t('retry_connect'), 'retry', { pair: true }],
      };
    }
    return localizeSpec(statusSpecKeys[view?.status] || fallbackStatusSpecKeys);
  }

  function renderCardView(host, entry, view) {
    appendNotice(host.doc, host.dom.body, t('card_totp_title', entry.title?.trim() || t('untitled')), entry.username, { icon: 'clock' });
    const fill = host.button(t('fill_totp'), () => host.request('release', { entryToken: entry.entryToken, intent: 'fill' }), 'kl-primary');
    const copy = host.button(t('copy_totp'), () => host.request('release', { entryToken: entry.entryToken, intent: 'copyTotp' }), 'kl-action kl-copy');
    appendActions(host.doc, host.dom.body, fill, copy, host.button(t('switch_account'), () => host.render(view)));
    return fill;
  }

  function renderReadyView(host, view, state) {
    const { body, input, searchBox, results, close } = host.dom;
    if (!state.keepSearch) {
      input.value = state.search;
      body.append(searchBox, results);
    }
    updateClearSearch(host.dom);
    results.replaceChildren();
    let first = close;
    let hasPasskeys = false;
    if (state.fieldSet !== 'totp' && Array.isArray(view.passkeyCandidates) && view.passkeyCandidates.length > 0) {
      const needle = (state.search || '').trim().toLowerCase();
      const filtered = needle
        ? view.passkeyCandidates.filter(pk =>
            [pk.username, pk.entryTitle, pk.userDisplayName]
              .some(value => typeof value === 'string' && value.toLowerCase().includes(needle)))
        : view.passkeyCandidates;
      if (filtered.length > 0) {
        hasPasskeys = true;
        results.append(createNode(host.doc, 'small', 'kl-group', t('group_passkey')));
        for (const pk of filtered) {
          const row = host.button('', () => host.request('signPasskey', { entryToken: pk.entryToken }), 'kl-candidate kl-passkey-candidate');
          const primary = pk.username || pk.entryTitle || t('untitled');
          const secondary = pk.userDisplayName || (pk.username ? pk.entryTitle : '');
          const avatar = createNode(host.doc, 'span', 'kl-avatar teal');
          avatar.setAttribute('aria-hidden', 'true');
          avatar.append(createIcon(host.doc, 'fingerprint'));
          const summary = createNode(host.doc, 'span', 'kl-summary');
          summary.append(createNode(host.doc, 'strong', 'kl-title', primary));
          if (secondary) summary.append(createNode(host.doc, 'small', 'kl-username', secondary));
          row.append(avatar, summary);
          results.append(row);
          if (first === close) first = row;
        }
      }
    }
    const candidates = Array.isArray(view.candidates) ? view.candidates : [];
    if (state.relayCard && state.fieldSet === 'totp' && state.intent === 'fill' && view.relayEntryToken) {
      const entry = candidates.find((item) => item.hasTotp && item.entryToken === view.relayEntryToken);
      if (entry) { host.showCard(entry, view); return null; }
    }
    let lastGroup;
    let needsSep = hasPasskeys;
    for (const entry of candidates) {
      if (state.fieldSet === 'totp' && !entry.hasTotp) continue;
      const row = buildCandidateRow(host.doc, entry, host.button('', () => {
        host.selectedEntry = entry;
        if (state.fieldSet === 'totp' && state.intent === 'fill') host.showCard(entry, view);
        else host.request('release', { entryToken: entry.entryToken, intent: state.intent });
      }, 'kl-candidate'));
      const group = entry.entryToken === view.relayEntryToken
        ? t('group_recent')
        : (matchLabelKeys[entry.matchLevel] ? t(matchLabelKeys[entry.matchLevel]) : undefined);
      if (group && group !== lastGroup) {
        results.append(createNode(host.doc, 'small', needsSep ? 'kl-group kl-group-sep' : 'kl-group', group));
        needsSep = false;
      } else if (needsSep) {
        results.append(createNode(host.doc, 'small', 'kl-group kl-group-sep', t('group_passwords')));
        needsSep = false;
      }
      lastGroup = group;
      results.append(row);
      if (first === close) first = row;
    }
    if (first === close) {
      results.append(createNode(host.doc, 'p', 'kl-description', state.search ? t('empty_search_results') : t('empty_matching_accounts')));
      return input;
    }
    return first;
  }

  function renderConfirmationView(host, view) {
    const { body } = host.dom;
    const title = host.selectedEntry?.title?.trim() || t('untitled');
    const action = view.intent === 'copyTotp'
      ? t('copy_totp')
      : t('fill_field', t(fieldNameKeys[host.fieldSet] || 'field_login_info'));
    appendNotice(host.doc, body, t('confirm_recipient_title'), t('confirm_detail', [title, action]), { tone: 'warning', icon: 'warning' });
    const origins = createNode(host.doc, 'dl', 'kl-origins');
    const addOrigin = (label, value) => {
      const destination = createNode(host.doc, 'dd', 'kl-destination', value);
      destination.dir = 'ltr';
      origins.append(createNode(host.doc, 'dt', 'kl-group', label), destination);
    };
    if (view.topOrigin && view.topOrigin !== view.targetOrigin) addOrigin(t('origin_current_page'), view.topOrigin);
    addOrigin(t('origin_target_form'), view.targetOrigin);
    body.append(origins);
    const cancel = host.button(t('cancel'), () => host.closeMenu());
    const confirmLabel = view.intent === 'copyTotp' ? t('confirm_copy') : t('confirm_fill');
    const confirm = host.button(confirmLabel, () => host.request('release', {
      entryToken: view.entryToken, intent: view.intent, confirmationToken: view.confirmationToken,
    }), 'kl-primary');
    appendActions(host.doc, body, cancel, confirm);
    return cancel;
  }

  function renderWebTotpView(host, spec) {
    if (spec.busy) {
      host.dom.panel.setAttribute('aria-busy', 'true');
      appendWaiting(host.doc, host.dom.body, spec.title);
    } else {
      appendNotice(host.doc, host.dom.body, spec.title, spec.text, spec);
    }
    const buttons = spec.buttons.map(([label, op, arg3, arg4]) => {
      const params = arg3 && typeof arg3 === 'object' ? arg3 : undefined;
      const className = typeof arg3 === 'string' ? arg3 : arg4;
      return host.button(label, () => (op === 'close' ? host.closeMenu() : host.request(op, params)), className);
    });
    appendActions(host.doc, host.dom.body, ...buttons);
    return buttons[0];
  }

  function renderStatusView(host, view, pendingPairingId) {
    if (view?.status === 'connecting') {
      host.dom.panel.setAttribute('aria-busy', 'true');
      appendWaiting(host.doc, host.dom.body, t('waiting_connect_keeva'));
      return host.dom.panel;
    }
    const spec = resolveStatusSpec(view, pendingPairingId, host);
    appendNotice(host.doc, host.dom.body, spec.title, spec.text, spec);
    const specs = spec.buttons || (spec.button ? [spec.button] : []);
    if (!specs.length) return host.dom.panel;
    const buttons = specs.map(([label, op, params, className]) =>
      host.button(label, () => host.request(op, params), className));
    appendActions(host.doc, host.dom.body, ...buttons);
    if (specs[0]?.[3] === 'kl-danger') return host.dom.panel;
    return buttons[0];
  }

  function renderPasskeyPanel(doc, view, { rpId, onClose, onSelect, onUnlock, onCreateConfirm }) {
    const isInlineCreate = view.status === 'passkeyCreateReady';
    const panel = createNode(doc, 'section', 'kl-panel');
    panel.tabIndex = -1;
    panel.dataset.klColor = 'ocean';
    panel.dataset.klTheme = 'system';
    panel.dataset.klIcons = 'mingcute';
    panel.dataset.klMaterial = 'standard';
    panel.setAttribute('role', 'dialog');
    panel.setAttribute('aria-label', isInlineCreate ? t('passkey_save_title') : t('group_passkey'));
    panel.addEventListener('keydown', (event) => {
      handlePanelKeydown(event, panel, onClose);
    });
    const brand = createNode(doc, 'img', 'kl-brand');
    brand.src = globalThis.KeevaAssets?.brandUrl || 'brand.png';
    brand.alt = '';
    const heading = createNode(doc, 'strong', 'kl-heading', isInlineCreate ? t('passkey_save_title') : t('group_passkey'));
    const source = createNode(doc, 'bdi', 'kl-origin', isInlineCreate ? '' : (rpId || ''));
    source.dir = 'ltr';
    const labels = createNode(doc, 'div', 'kl-labels');
    labels.append(heading, source);
    const close = createNode(doc, 'button', 'kl-close');
    close.type = 'button';
    close.setAttribute('aria-label', t('close'));
    close.append(createIcon(doc, 'close'));
    close.addEventListener('click', (event) => {
      if (event.isTrusted === true) onClose();
    });
    const header = createNode(doc, 'header', 'kl-header');
    header.append(brand, labels, close);
    const body = createNode(doc, 'div', 'kl-body');
    if (view.status === 'passkeyCandidates') {
      const card = createNode(doc, 'div', 'kl-card-list');
      for (const candidate of view.items ?? []) {
        const row = createNode(doc, 'button', 'kl-candidate');
        row.type = 'button';
        const primary = candidate.username || candidate.entryTitle || t('untitled');
        const secondary = candidate.userDisplayName || (candidate.username ? candidate.entryTitle : '');
        const avatar = createNode(doc, 'span', 'kl-avatar teal');
        avatar.setAttribute('aria-hidden', 'true');
        avatar.append(createIcon(doc, 'fingerprint'));
        const summary = createNode(doc, 'span', 'kl-summary');
        summary.append(createNode(doc, 'strong', 'kl-title', primary));
        if (secondary) summary.append(createNode(doc, 'small', 'kl-username', secondary));
        row.append(avatar, summary);
        row.addEventListener('click', (event) => {
          if (event.isTrusted === true) onSelect(candidate);
        });
        card.append(row);
      }
      body.append(card);
    } else if (isInlineCreate) {
      appendNotice(doc, body, rpId || '', view.username || view.userDisplayName || '', { tone: 'success', icon: 'fingerprint' });
      const saveBtn = createNode(doc, 'button', 'kl-primary', t('save'));
      saveBtn.type = 'button';
      saveBtn.addEventListener('click', (event) => {
        if (event.isTrusted === true) onCreateConfirm?.();
      });
      appendActions(doc, body, saveBtn);
    } else if (view.status === 'locked') {
      appendNotice(doc, body, t('status_locked_title'), '', { tone: 'warning', icon: 'lock' });
      const unlockBtn = createNode(doc, 'button', 'kl-primary', t('unlock_keeva'));
      unlockBtn.type = 'button';
      unlockBtn.addEventListener('click', (event) => {
        if (event.isTrusted === true) onUnlock();
      });
      const openBtn = createNode(doc, 'button', 'kl-action', t('open_keeva'));
      openBtn.type = 'button';
      openBtn.addEventListener('click', (event) => {
        if (event.isTrusted === true) onUnlock({ openWindow: true });
      });
      appendActions(doc, body, unlockBtn, openBtn);
    } else if (view.status === 'passkeyCreatePending') {
      const strip = createNode(doc, 'div', 'kl-strip');
      strip.setAttribute('role', 'status');
      const iconWrap = createNode(doc, 'span', 'kl-strip-icon');
      iconWrap.append(createIcon(doc, 'fingerprint'));
      strip.append(iconWrap, createNode(doc, 'span', 'kl-strip-text', t('passkey_confirm_in_keeva')));
      body.append(strip);
    } else {
      panel.setAttribute('aria-busy', 'true');
      const strip = createNode(doc, 'div', 'kl-strip');
      strip.setAttribute('role', 'status');
      const spinner = createNode(doc, 'span', 'kl-spinner');
      spinner.setAttribute('aria-hidden', 'true');
      strip.append(spinner, createNode(doc, 'span', 'kl-strip-text', t('waiting_verifying')));
      body.append(strip);
    }
    panel.append(header, body);
    return panel;
  }

  globalThis.KeevaUIViews = Object.freeze({
    configure,
    createIcon,
    focusElement,
    updateClearSearch,
    appendWaiting,
    buildPanelShell,
    resolveHeading,
    resolveWaitingText,
    resolveWebTotpSpec,
    resolveWebTotpToast,
    resolveWebCredentialToast,
    renderCardView,
    renderReadyView,
    renderConfirmationView,
    renderWebTotpView,
    renderStatusView,
    renderPasskeyPanel,
  });
})();
