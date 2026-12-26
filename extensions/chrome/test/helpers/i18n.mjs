import { readFileSync } from 'node:fs';
import '../../i18n.js';

export function loadLocale(locale) {
  const url = new URL(`../../_locales/${locale}/messages.json`, import.meta.url);
  return JSON.parse(readFileSync(url, 'utf8'));
}

export function setTestLocale(locale = 'zh_CN') {
  globalThis.KeevaI18n.setCatalog(loadLocale(locale), locale);
}

export function createChromeI18n(locale = 'zh_CN') {
  const catalog = loadLocale(locale);
  const previous = globalThis.KeevaI18n;
  const resolve = (key, subs) => {
    const entry = catalog[key];
    if (!entry) return '';
    const list = Array.isArray(subs) ? subs : subs === undefined || subs === null ? [] : [subs];
    const placeholders = {};
    for (const [name, spec] of Object.entries(entry.placeholders || {})) {
      placeholders[name.toLowerCase()] = spec?.content || '';
    }
    const resolvePos = (text) =>
      text.replace(/\$([1-9])|\$\$/g, (m, i) => (m === '$$' ? '$' : String(list[Number(i) - 1] ?? '')));
    return entry.message.replace(/\$([A-Za-z0-9_@]+)\$|\$([1-9])|\$\$/g, (m, name, i) => {
      if (m === '$$') return '$';
      if (i !== undefined) return String(list[Number(i) - 1] ?? '');
      const content = placeholders[name.toLowerCase()];
      return content !== undefined ? resolvePos(content) : m;
    });
  };
  return {
    getMessage: (key, subs) => resolve(key, subs),
    getUILanguage: () => locale.replace(/_/g, '-'),
    _previous: previous,
  };
}
