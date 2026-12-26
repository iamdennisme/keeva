(() => {
  'use strict';
  let catalogOverride = null;
  let localeOverride = null;

  function formatEntry(entry, subs) {
    const template = typeof entry === 'string' ? entry : entry?.message;
    if (typeof template !== 'string' || !template) return '';
    const list = Array.isArray(subs) ? subs : subs === undefined || subs === null ? [] : [subs];
    const placeholders = {};
    if (entry && typeof entry === 'object' && entry.placeholders && typeof entry.placeholders === 'object') {
      for (const [name, spec] of Object.entries(entry.placeholders)) {
        placeholders[name.toLowerCase()] = typeof spec?.content === 'string' ? spec.content : '';
      }
    }
    const resolvePositional = (text) =>
      text.replace(/\$([1-9])|\$\$/g, (match, index) => (match === '$$' ? '$' : String(list[Number(index) - 1] ?? '')));
    return template.replace(/\$([A-Za-z0-9_@]+)\$|\$([1-9])|\$\$/g, (match, name, index) => {
      if (match === '$$') return '$';
      if (index !== undefined) return String(list[Number(index) - 1] ?? '');
      const content = placeholders[name.toLowerCase()];
      return content !== undefined ? resolvePositional(content) : match;
    });
  }

  function t(key, subs) {
    if (catalogOverride && Object.hasOwn(catalogOverride, key)) {
      const value = formatEntry(catalogOverride[key], subs);
      if (value) return value;
    }
    const getMessage = globalThis.chrome?.i18n?.getMessage;
    if (typeof getMessage === 'function') {
      const value = getMessage.call(globalThis.chrome.i18n, key, subs);
      if (value) return value;
    }
    return key;
  }

  function uiLanguage() {
    if (localeOverride) return localeOverride.replace(/_/g, '-');
    const getUILanguage = globalThis.chrome?.i18n?.getUILanguage;
    if (typeof getUILanguage === 'function') {
      const lang = getUILanguage.call(globalThis.chrome.i18n);
      if (lang) return String(lang).replace(/_/g, '-');
    }
    return 'en';
  }

  function setCatalog(messages, locale = 'en') {
    catalogOverride = messages && typeof messages === 'object' ? messages : null;
    localeOverride = typeof locale === 'string' && locale ? locale : null;
  }

  function resetCatalog() {
    catalogOverride = null;
    localeOverride = null;
  }

  globalThis.KeevaI18n = Object.freeze({ t, uiLanguage, setCatalog, resetCatalog });
})();
