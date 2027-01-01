(() => {
  'use strict';
  const { editable, extractFieldInput, materializeForm, planFor } = KeevaForms;
  const CONTAINER_SEL = '[role="form"],dialog,fieldset,section,main';
  const SUBMIT_BUTTON_SEL = 'button[type="submit"],button:not([type]),input[type="submit"]';
  const ACTION_BUTTON_SEL = 'button[type="submit"],button[type="button"],button:not([type]),input[type="submit"],[role="button"]';
  const OWNER_SEL = `input,form,${CONTAINER_SEL}`;

  function isToggleOrResetButton(button) {
    if (!button || button.disabled || button.matches?.(':disabled')) return true;
    const rawType = String(button.type || button.getAttribute?.('type') || '').toLowerCase();
    if (rawType === 'reset') return true;
    if (button.getAttribute?.('aria-disabled') === 'true') return true;
    if (typeof button.getAttribute === 'function') {
      for (const attr of ['aria-pressed', 'aria-expanded', 'aria-haspopup']) {
        if (button.getAttribute(attr) !== null) return true;
      }
    }
    return false;
  }

  function isNativeFormSubmitButton(button) {
    if (!button || !(button.form || button.closest?.('form'))) return false;
    const tag = String(button.tagName || '').toUpperCase();
    const attrType = String(button.getAttribute?.('type') || '').toLowerCase();
    if (tag === 'BUTTON') {
      return button.type !== 'button' && attrType !== 'button' && attrType !== 'reset';
    }
    if (tag === 'INPUT') {
      return button.type === 'submit' || attrType === 'submit';
    }
    return false;
  }

  function extractActionLabel(button) {
    if (!button) return '';
    const tag = String(button.tagName || '').toUpperCase();
    const primary = tag === 'INPUT' ? button.value : button.textContent;
    const aria = button.getAttribute?.('aria-label');
    const title = button.getAttribute?.('title');
    return [primary, aria, title]
      .filter(Boolean)
      .map((item) => String(item).trim())
      .filter(Boolean)
      .join(' ');
  }

  function captureVisible(field) {
    if (!field || field.disabled || field.hidden || (field.type === 'password' && field.readOnly)) {
      return false;
    }
    if (field.matches?.(':disabled') || field.closest?.('[inert],[hidden],[aria-hidden="true"]')) {
      return false;
    }
    if (!field.getBoundingClientRect) return true;
    const rect = field.getBoundingClientRect();
    return (
      rect.width > 0 &&
      rect.height > 0 &&
      (typeof field.checkVisibility !== 'function' ||
        field.checkVisibility({ visibilityProperty: true, opacityProperty: true }))
    );
  }
  const CONTEXT_SEL = 'button,legend,h1,h2,[role="heading"]';
  const RELEVANT_SEL = `${OWNER_SEL},${CONTEXT_SEL}`;
  const FIELD_ATTRS = new Set(['type', 'autocomplete', 'name', 'id', 'placeholder', 'aria-label', 'inputmode', 'pattern', 'maxlength', 'action', 'form', 'disabled', 'readonly']);
  const VIS_ATTRS = new Set(['hidden', 'inert', 'aria-hidden']);
  const RELEVANT_ATTRS = [...FIELD_ATTRS, ...VIS_ATTRS];
  const MAX_SHADOW_DEPTH = 6;
  const isOpaqueOrigin = () => globalThis.location?.origin === 'null' || globalThis.origin === 'null';

  function isHtmlDocument(doc = document) {
    const root = doc?.documentElement;
    if (!root) return false;
    if (typeof globalThis.HTMLElement === 'function' && !(root instanceof globalThis.HTMLElement)) return false;
    if (root.namespaceURI !== undefined && root.namespaceURI !== 'http://www.w3.org/1999/xhtml') return false;
    return true;
  }

  function queryInputsDeep(host) {
    const collected = Array.from(document.querySelectorAll('input') || []);
    if (typeof document.createTreeWalker !== 'function' || !globalThis.NodeFilter?.SHOW_ELEMENT) {
      return collected;
    }
    const seen = new Set(collected);
    const visitRoot = (root, depth) => {
      if (!root || depth > MAX_SHADOW_DEPTH) return;
      const walker = document.createTreeWalker(root, globalThis.NodeFilter.SHOW_ELEMENT);
      let node = walker.nextNode();
      while (node) {
        if (node !== host && node.shadowRoot) {
          for (const input of node.shadowRoot.querySelectorAll?.('input') || []) {
            if (!seen.has(input)) {
              seen.add(input);
              collected.push(input);
            }
          }
          visitRoot(node.shadowRoot, depth + 1);
        }
        node = walker.nextNode();
      }
    };
    visitRoot(document.documentElement, 0);
    return collected;
  }

  function activeElementDeep() {
    let active = document.activeElement;
    let depth = 0;
    while (active?.shadowRoot?.activeElement && depth < MAX_SHADOW_DEPTH) {
      active = active.shadowRoot.activeElement;
      depth++;
    }
    return active || null;
  }

  function extractGroupContext(owner) {
    const path = location.pathname || '';
    if (!owner) return { path, controlLabels: [], ownerMeta: [] };
    const controls = owner.querySelectorAll?.(
      'button[type="submit"],button:not([type]),input[type="submit"],legend,h1,h2,[role="heading"]',
    ) || [];
    const controlLabels = Array.from(controls, (node) =>
      String(node.tagName === 'INPUT' ? node.value || '' : node.textContent || '').trim(),
    ).filter(Boolean);
    const ownerMeta = [owner.id, owner.name, owner.action, owner.getAttribute?.('aria-label')]
      .filter(Boolean)
      .map((item) => String(item).trim())
      .filter(Boolean);
    return { path, controlLabels, ownerMeta };
  }

  function collectRawFormGroups(host) {
    const groups = new Map();
    for (const field of queryInputsDeep(host)) {
      const owner = field.form || field.closest?.(CONTAINER_SEL) || null;
      if (!groups.has(owner)) groups.set(owner, []);
      groups.get(owner).push(field);
    }
    return [...groups].map(([owner, fields]) => {
      const visibleFields = fields.filter(editable);
      return {
        owner,
        fields,
        visibleFields,
        rawFields: visibleFields.map(extractFieldInput),
        context: extractGroupContext(owner),
      };
    });
  }

  function resolveCaptureOwner(target) {
    if (!target) return null;
    if (String(target.tagName || '').toUpperCase() === 'FORM') return target;
    return target.form || target.closest?.(`form,${CONTAINER_SEL}`) || null;
  }

  function collectCaptureGroupFor(target, host) {
    const owner = resolveCaptureOwner(target);
    if (!owner) return null;
    const isForm = String(owner.tagName || '').toUpperCase() === 'FORM';
    const fields = queryInputsDeep(host).filter((field) => {
      if (field.form === owner || owner.contains?.(field)) return true;
      if (isForm) return false;
      const fieldOwner = field.form || field.closest?.(CONTAINER_SEL) || null;
      return fieldOwner === owner;
    });
    const visibleFields = fields.filter(captureVisible);
    const hiddenFields = fields.filter(
      (field) =>
        field &&
        !field.disabled &&
        field.type !== 'password' &&
        !visibleFields.includes(field) &&
        String(field.value || '').trim().length > 0,
    );
    return {
      owner,
      visibleFields,
      hiddenFields,
      hiddenRawFields: hiddenFields.map(extractFieldInput),
      hiddenValues: hiddenFields.map((field) => String(field.value || '')),
      group: {
        context: extractGroupContext(owner),
        fields: visibleFields.map(extractFieldInput),
      },
    };
  }

  function sameFieldList(a, b) {
    if (a.length !== b.length) return false;
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) return false;
    }
    return true;
  }

  function createFormClassifier(send) {
    let cache = null;
    let dirty = true;
    let generation = 0;

    async function classify(host, fallbackField = null, { allowCached = false } = {}) {
      const validFallback = fallbackField && editable(fallbackField) ? fallbackField : null;
      if (allowCached && !dirty && cache && cache.fallbackEl === validFallback) {
        return {
          groups: cache.groups,
          fallbackRole: cache.fallbackRole,
          fallbackField: validFallback,
          inputCount: cache.inputCount,
        };
      }

      const gen = generation;
      const rawGroups = collectRawFormGroups(host);
      let inputCount = 0;
      for (const group of rawGroups) inputCount += group.fields.length;
      const fallbackRaw = validFallback ? extractFieldInput(validFallback) : null;
      if (rawGroups.length === 0 && !fallbackRaw) {
        const emptyResult = { groups: [], fallbackRole: null, fallbackField: null, inputCount: 0 };
        if (gen === generation) {
          cache = { key: '', groups: [], fallbackEl: null, fallbackRole: null, inputCount: 0 };
          dirty = false;
        }
        return emptyResult;
      }

      const payloadGroups = rawGroups.map((group) => ({
        context: group.context,
        fields: group.rawFields,
      }));
      const cacheKey = JSON.stringify({ groups: payloadGroups, fallback: fallbackRaw });

      if (
        cache &&
        cache.key === cacheKey &&
        cache.fallbackEl === validFallback &&
        cache.groups.length === rawGroups.length &&
        cache.groups.every((cached, idx) => sameFieldList(cached.visibleFields, rawGroups[idx].visibleFields))
      ) {
        if (gen === generation) dirty = false;
        return {
          groups: cache.groups,
          fallbackRole: cache.fallbackRole,
          fallbackField: validFallback,
          inputCount: cache.inputCount,
        };
      }

      const reply = await send({
        action: 'classifyForms',
        groups: payloadGroups,
        fallbackField: fallbackRaw,
      });
      const isTransientFailure =
        !reply ||
        reply.status === 'offline' ||
        reply.status === 'cancelled' ||
        !Array.isArray(reply.groups);
      if (isTransientFailure) {
        const emptyGroups = rawGroups.map((group) => ({
          fields: group.fields,
          visibleFields: group.visibleFields,
          form: materializeForm(group.visibleFields, null),
          explicitTotp: [],
        }));
        return {
          groups: emptyGroups,
          fallbackRole: null,
          fallbackField: validFallback,
          inputCount,
          failed: true,
        };
      }

      const resultGroups = reply.groups;
      const classifiedGroups = rawGroups.map((group, idx) => {
        const result = resultGroups[idx];
        const explicitTotp = Array.isArray(result?.explicitTotp)
          ? result.explicitTotp.map((i) => group.visibleFields[i]).filter(Boolean)
          : [];
        return {
          fields: group.fields,
          visibleFields: group.visibleFields,
          form: materializeForm(group.visibleFields, result),
          explicitTotp,
        };
      });
      const fallbackRole = typeof reply.fallback === 'string' ? reply.fallback : null;
      if (gen === generation) {
        cache = {
          key: cacheKey,
          groups: classifiedGroups,
          fallbackEl: validFallback,
          fallbackRole,
          inputCount,
        };
        dirty = false;
      }
      return { groups: classifiedGroups, fallbackRole, fallbackField: validFallback, inputCount };
    }

    function cached() {
      if (dirty || !cache) return null;
      return {
        groups: cache.groups,
        fallbackRole: cache.fallbackRole,
        fallbackField: cache.fallbackEl,
        inputCount: cache.inputCount,
      };
    }

    function invalidate() {
      generation++;
      dirty = true;
      cache = null;
    }

    return { classify, cached, invalidate };
  }

  function plan(collection, field) {
    for (const form of collection) {
      const result = planFor(form, field);
      if (result) return result;
    }
    return null;
  }

  function webTotpFields(classifiedGroups) {
    if (document.hidden || isOpaqueOrigin() || !Array.isArray(classifiedGroups)) return [];
    const matches = [];
    for (const group of classifiedGroups) {
      for (const field of group.explicitTotp || []) {
        if (!field.isConnected) continue;
        const rect = field.getBoundingClientRect();
        if (rect.bottom > 0 && rect.right > 0 && rect.top < innerHeight && rect.left < innerWidth) {
          matches.push(field);
        }
      }
    }
    return matches;
  }

  function isInputSubtreeNode(node, host) {
    if (!node || node === host || (node.nodeType !== undefined && node.nodeType !== 1)) return false;
    return Boolean(node.tagName === 'INPUT' || node.querySelector?.('input') || node.shadowRoot);
  }

  function isRelevantNode(node, host) {
    if (!node || node === host || (node.nodeType !== undefined && node.nodeType !== 1)) return false;
    return Boolean(node.tagName === 'INPUT' || node.matches?.(RELEVANT_SEL) || node.querySelector?.(RELEVANT_SEL) || node.shadowRoot);
  }

  function isRelevantMutation(record, { host, anchor, selectionField, hasInputs = true }) {
    const target = record.target;
    if (!target || target === host) return false;
    if (!hasInputs && !anchor && !selectionField) {
      if (record.type !== 'childList') return false;
      return [...(record.addedNodes || [])].some((node) => isInputSubtreeNode(node, host));
    }
    if (record.type === 'attributes') {
      if (FIELD_ATTRS.has(record.attributeName)) {
        return Boolean(target.tagName === 'INPUT' || target.tagName === 'FORM' || target.matches?.(RELEVANT_SEL));
      }
      if (!VIS_ATTRS.has(record.attributeName)) return false;
      return Boolean(
        target.tagName === 'INPUT' ||
          target === anchor ||
          target === selectionField ||
          target.contains?.(anchor) ||
          target.contains?.(selectionField) ||
          target.querySelector?.('input'),
      );
    }
    if (record.type !== 'childList') return false;
    if ((selectionField && !selectionField.isConnected) || (anchor && !anchor.isConnected)) return true;
    if (target.matches?.(CONTEXT_SEL) || target.closest?.(CONTEXT_SEL)) return true;
    return [...(record.addedNodes || []), ...(record.removedNodes || [])].some((node) => isRelevantNode(node, host));
  }

  globalThis.KeevaContentDom = Object.freeze({
    isHtmlDocument,
    isOpaqueOrigin,
    queryInputsDeep,
    activeElementDeep,
    collectRawFormGroups,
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
  });
})();
