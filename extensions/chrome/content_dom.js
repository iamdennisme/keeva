(() => {
  'use strict';
  const { editable, extractFieldInput, materializeForm, planFor } = KeevaForms;
  const OWNER_SEL = 'input,form,[role="form"],dialog,fieldset,section,main';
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
      const owner = field.form || field.closest?.('[role="form"],dialog,fieldset,section,main') || null;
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

  function sameFieldList(a, b) {
    if (a.length !== b.length) return false;
    for (let i = 0; i < a.length; i++) {
      if (a[i] !== b[i]) return false;
    }
    return true;
  }

  function createFormClassifier(send) {
    let cache = null;

    async function classify(host, fallbackField = null) {
      const rawGroups = collectRawFormGroups(host);
      const validFallback = fallbackField && editable(fallbackField) ? fallbackField : null;
      const fallbackRaw = validFallback ? extractFieldInput(validFallback) : null;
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
        return {
          groups: cache.groups,
          fallbackRole: cache.fallbackRole,
          fallbackField: validFallback,
        };
      }

      const reply = await send({
        action: 'classifyForms',
        groups: payloadGroups,
        fallbackField: fallbackRaw,
      });
      const resultGroups = Array.isArray(reply?.groups) ? reply.groups : [];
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
      const fallbackRole = typeof reply?.fallback === 'string' ? reply.fallback : null;
      cache = {
        key: cacheKey,
        groups: classifiedGroups,
        fallbackEl: validFallback,
        fallbackRole,
      };
      return { groups: classifiedGroups, fallbackRole, fallbackField: validFallback };
    }

    function invalidate() {
      cache = null;
    }

    return { classify, invalidate };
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

  function isRelevantNode(node, host) {
    if (!node || node === host || (node.nodeType !== undefined && node.nodeType !== 1)) return false;
    return Boolean(node.tagName === 'INPUT' || node.matches?.(RELEVANT_SEL) || node.querySelector?.(RELEVANT_SEL) || node.shadowRoot);
  }

  function isRelevantMutation(record, { host, anchor, selectionField }) {
    const target = record.target;
    if (!target || target === host) return false;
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
    createFormClassifier,
    plan,
    webTotpFields,
    isRelevantMutation,
    RELEVANT_ATTRS,
  });
})();
