import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
import { setImmediate as settle } from 'node:timers/promises';
import { loadLocale, createChromeI18n } from './helpers/i18n.mjs';
import '../i18n.js';
import '../ui_views.js';

const CJK_RE = /[\u4e00-\u9fff]/;
const PLACEHOLDER_TOKEN_RE = /\$([A-Za-z0-9_@]+)\$/g;

function placeholderNames(entry) {
  return [...String(entry?.message || '').matchAll(PLACEHOLDER_TOKEN_RE)]
    .map((m) => m[1].toLowerCase())
    .sort();
}

test('en and zh_CN catalogs have exact key parity, placeholder parity, non-empty messages, and no CJK in en', () => {
  const en = loadLocale('en');
  const zh = loadLocale('zh_CN');
  const enKeys = Object.keys(en).sort();
  const zhKeys = Object.keys(zh).sort();
  assert.deepEqual(enKeys, zhKeys);
  assert.ok(enKeys.length >= 100, `expected comprehensive catalog, got ${enKeys.length}`);

  for (const key of enKeys) {
    assert.equal(typeof en[key]?.message, 'string', `${key}: en message must be string`);
    assert.equal(typeof zh[key]?.message, 'string', `${key}: zh_CN message must be string`);
    assert.ok(en[key].message.trim().length > 0, `${key}: en message must be non-empty`);
    assert.ok(zh[key].message.trim().length > 0, `${key}: zh_CN message must be non-empty`);
    assert.equal(CJK_RE.test(en[key].message), false, `${key}: en message must not contain CJK`);

    assert.deepEqual(
      placeholderNames(en[key]),
      placeholderNames(zh[key]),
      `${key}: placeholder tokens differ between en and zh_CN`,
    );
    const enPhKeys = Object.keys(en[key].placeholders || {}).sort();
    const zhPhKeys = Object.keys(zh[key].placeholders || {}).sort();
    assert.deepEqual(enPhKeys, zhPhKeys, `${key}: placeholder definitions differ`);
    for (const ph of enPhKeys) {
      assert.equal(
        en[key].placeholders[ph].content,
        zh[key].placeholders[ph].content,
        `${key}.${ph}: placeholder content differs`,
      );
    }
    for (const used of placeholderNames(en[key])) {
      assert.ok(enPhKeys.includes(used), `${key}: placeholder $${used}$ missing definition`);
    }
  }
});

test('manifest.json declares default_locale en and every __MSG_*__ key exists in both catalogs', async () => {
  const manifestText = await readFile(new URL('../manifest.json', import.meta.url), 'utf8');
  const manifest = JSON.parse(manifestText);
  assert.equal(manifest.default_locale, 'en');
  assert.equal(manifest.content_scripts[0].js.indexOf('i18n.js') < manifest.content_scripts[0].js.indexOf('ui_views.js'), true);
  assert.ok(manifest.content_scripts[0].js.includes('i18n.js'));
  assert.equal(manifest.content_scripts[2].js.indexOf('i18n.js') < manifest.content_scripts[2].js.indexOf('ui_views.js'), true);
  assert.ok(manifest.content_scripts[2].js.includes('i18n.js'));

  const tokens = [...manifestText.matchAll(/__MSG_([A-Za-z0-9_@]+)__/g)].map((m) => m[1]);
  assert.ok(tokens.length >= 3);
  const en = loadLocale('en');
  const zh = loadLocale('zh_CN');
  for (const key of tokens) {
    assert.ok(Object.hasOwn(en, key), `en missing manifest key ${key}`);
    assert.ok(Object.hasOwn(zh, key), `zh_CN missing manifest key ${key}`);
  }
});

test('KeevaI18n substitutes Chrome named placeholders, positional tokens, and $$ escapes', () => {
  globalThis.KeevaI18n.setCatalog({
    greeting: {
      message: 'Fill $FIELD$ for $$100 ($1)',
      placeholders: { field: { content: '$1' } },
    },
    pair: {
      message: '$TITLE$ · $ACTION$',
      placeholders: {
        title: { content: '$1' },
        action: { content: '$2' },
      },
    },
  }, 'en');
  try {
    assert.equal(globalThis.KeevaI18n.t('greeting', 'password'), 'Fill password for $100 (password)');
    assert.equal(globalThis.KeevaI18n.t('pair', ['Acme', 'Copy code']), 'Acme · Copy code');
    assert.equal(globalThis.KeevaI18n.t('missing_key'), 'missing_key');
    assert.equal(globalThis.KeevaI18n.uiLanguage(), 'en');
  } finally {
    globalThis.KeevaI18n.resetCatalog();
  }
});

test('ui_views.js renders all statuses, errors, waiting texts, and headings cleanly in en and zh_CN', () => {
  const enKeys = new Set(Object.keys(loadLocale('en')));
  const statuses = [
    'appNotRunning', 'serviceDisabled', 'hostMissing', 'unpaired', 'paired', 'locked',
    'revoked', 'hostChanged', 'busy', 'denied', 'classifierUnavailable', 'reloadRequired',
    'cancelled', 'copied', 'filled', 'unknownStatus',
  ];
  const webTotpErrors = [
    'readbackUncertain', 'readOnly', 'draftActive', 'saveBlocked', 'saveFailed', 'busy',
    'cancelled', 'denied', 'unsupported', 'timeout', 'unavailable', 'noQrFound', 'notOtpAuth',
    'unsupportedHotp', 'multipleQrCodes', 'invalidConfig', 'tooLarge', 'invalidImage',
    'invalidUpload', 'unsupportedFormat', 'unknownCode',
  ];

  for (const locale of ['en', 'zh_CN']) {
    const catalog = loadLocale(locale);
    globalThis.KeevaI18n.setCatalog(catalog, locale);
    try {
      const dummyHost = { canWebTotp: () => false, pageCanWebTotp: false };
      for (const status of statuses) {
        const toast = globalThis.KeevaUIViews.resolveWebTotpToast({ status });
        if (toast) {
          assert.ok(toast.title.length > 0 && !enKeys.has(toast.title), `${locale}:${status} leaked key ${toast.title}`);
          if (toast.text) assert.ok(!enKeys.has(toast.text), `${locale}:${status} leaked text key ${toast.text}`);
        }
      }
      for (const code of webTotpErrors) {
        const spec = globalThis.KeevaUIViews.resolveWebTotpSpec({ status: 'webTotpError', code }, true);
        assert.ok(spec && spec.title.length > 0 && !enKeys.has(spec.title), `${locale}:${code} leaked title`);
        if (spec.text) assert.ok(!enKeys.has(spec.text), `${locale}:${code} leaked text`);
        for (const [label] of spec.buttons) {
          assert.ok(label.length > 0 && !enKeys.has(label), `${locale}:${code} leaked button ${label}`);
        }
      }
      for (const heading of [
        globalThis.KeevaUIViews.resolveHeading('webTotpPending', 'fill', 'totp'),
        globalThis.KeevaUIViews.resolveHeading('ready', 'copyTotp', 'totp'),
        globalThis.KeevaUIViews.resolveHeading('ready', 'fill', 'usernamePassword'),
        globalThis.KeevaUIViews.resolveWaitingText('unlock', 'locked', {}),
        globalThis.KeevaUIViews.resolveWaitingText('retry', 'serviceDisabled', { launch: true }),
        globalThis.KeevaUIViews.resolveWaitingText('retry', 'appNotRunning', { launch: true }),
        globalThis.KeevaUIViews.resolveWaitingText('retry', 'unpaired', { pair: true }),
        globalThis.KeevaUIViews.resolveWaitingText('retry', 'paired', {}),
        globalThis.KeevaUIViews.resolveWaitingText('retry', 'busy', {}),
      ]) {
        assert.ok(heading.length > 0 && !enKeys.has(heading), `${locale}: leaked heading/waiting ${heading}`);
        if (locale === 'en') assert.equal(CJK_RE.test(heading), false, `en leaked CJK: ${heading}`);
      }
      assert.equal(dummyHost.canWebTotp(), false);
    } finally {
      globalThis.KeevaI18n.resetCatalog();
    }
  }
  assert.equal(globalThis.KeevaUIViews.resolveHeading('ready', 'fill', 'username'), 'fill_field');
});

test('popup.js sets document.title and document.documentElement.lang from KeevaI18n', async () => {
  const code = await readFile(new URL('../popup.js', import.meta.url), 'utf8');
  for (const [locale, expectedLang, expectedTitle] of [
    ['en', 'en', 'Keeva Autofill'],
    ['zh_CN', 'zh-CN', 'Keeva 自动填充'],
  ]) {
    globalThis.KeevaI18n.setCatalog(loadLocale(locale), locale);
    try {
      const doc = {
        documentElement: { lang: '' },
        title: '',
        getElementById: () => ({}),
      };
      runInNewContext(code, {
        chrome: {
          runtime: {
            id: 'fixture-ext',
            onMessage: { addListener() {}, removeListener() {} },
            sendMessage: async () => ({ status: 'cancelled' }),
          },
        },
        crypto: { randomUUID: () => 'ctx-1' },
        document: doc,
        window: { close() {}, addEventListener() {} },
        KeevaI18n: globalThis.KeevaI18n,
        KeevaUI: { applyAppearance() {}, mount: () => ({ show() {}, destroy() {}, pairingEnded() {} }) },
      });
      await settle();
      assert.equal(doc.documentElement.lang, expectedLang);
      assert.equal(doc.title, expectedTitle);
    } finally {
      globalThis.KeevaI18n.resetCatalog();
    }
  }
});

test('worker onPasskeyCreated localizes toast title via chrome.i18n', async () => {
  const { createWorkerHandlers } = await import('../worker.mjs');
  const prevChrome = globalThis.chrome;
  try {
    for (const [locale, expectedTitle] of [
      ['en', 'Passkey saved'],
      ['zh_CN', '已保存通行密钥'],
    ]) {
      const sent = [];
      const browser = {
        storage: { local: { setAccessLevel: async () => {}, get: async () => ({}), set: async () => {} } },
        tabs: { query: async () => [], sendMessage: async (tabId, msg, opts) => { sent.push({ tabId, msg, opts }); } },
        runtime: { sendMessage: async () => {} },
      };
      globalThis.chrome = { i18n: createChromeI18n(locale) };
      const handlers = createWorkerHandlers(browser, { invalidate() {} });
      handlers.onPasskeyCreated(42);
      assert.equal(sent.length, 1);
      assert.deepEqual(sent[0].msg, { action: 'toast', title: expectedTitle, text: '', tone: 'success' });
    }
  } finally {
    globalThis.chrome = prevChrome;
  }
});
