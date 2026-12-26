#!/usr/bin/env python3
"""Static internationalization checks across Flutter, Chrome extension, Android, and macOS.

Usage:
    python3 -B tools/check_i18n.py
"""
from __future__ import annotations

import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HAN_RE = re.compile(r'[\u4e00-\u9fff]')
DART_COMMENT_AND_STRING_RE = re.compile(
    r"r'''[\s\S]*?'''|r\"\"\"[\s\S]*?\"\"\"|r'[^'\n]*'|r\"[^\"\n]*\"|"
    r"'''(?:\\.|(?!''').)*'''|\"\"\"(?:\\.|(?!\"\"\").)*\"\"\"|"
    r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|//[^\n]*|/\*.*?\*/",
    re.S,
)
JS_COMMENT_AND_STRING_RE = re.compile(
    r"`(?:\\.|[^`\\])*`|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|//[^\n]*|/\*.*?\*/",
    re.S,
)
ICU_SIMPLE_PLACEHOLDER_RE = re.compile(r'\{([A-Za-z_][A-Za-z0-9_]*)\}')
ICU_COMPLEX_PLACEHOLDER_RE = re.compile(r'\{([A-Za-z_][A-Za-z0-9_]*)\s*,\s*(?:plural|select|selectordinal)\s*,')
CHROME_NAMED_PLACEHOLDER_RE = re.compile(r'\$([A-Za-z0-9_@]+)\$')
CHROME_POS_PLACEHOLDER_RE = re.compile(r'(?<!\$)\$([1-9][0-9]*)')
MACOS_STRINGS_LINE_RE = re.compile(r'^\s*"((?:\\.|[^"\\])*)"\s*=\s*"((?:\\.|[^"\\])*)"\s*;\s*$')

DART_CJK_ALLOWLIST = frozenset({
    ('app/lib/pages/app_settings_appearance.dart', '简体中文'),
})
ARB_EN_CJK_ALLOWLIST = frozenset({
    'settingsLanguageZhHans',
})
ARB_ZH_FORBIDDEN_TERMS = (
    ('窗口材质', '手机可达外观页不得使用桌面术语「窗口材质」，改为平台自适应文案「界面材质」'),
    ('点击右上角', '编辑页不得使用桌面术语「点击右上角」，改为双端通用文案'),
)


def _strip_quotes(literal: str) -> str:
    if literal.startswith(("r'''", 'r"""')):
        return literal[4:-3]
    if literal.startswith(("'''", '"""')):
        return literal[3:-3]
    if literal.startswith(("r'", 'r"')):
        return literal[2:-1]
    if literal.startswith(("'", '"', '`')):
        return literal[1:-1]
    return literal


def _extract_arb_placeholders(message: str) -> set[str]:
    names = set(ICU_SIMPLE_PLACEHOLDER_RE.findall(message))
    names.update(ICU_COMPLEX_PLACEHOLDER_RE.findall(message))
    return names


def _extract_chrome_placeholders(entry: dict[str, object]) -> set[str]:
    msg = entry.get('message', '')
    if not isinstance(msg, str):
        return set()
    names = {m.lower() for m in CHROME_NAMED_PLACEHOLDER_RE.findall(msg)}
    names.update(f'${m}' for m in CHROME_POS_PLACEHOLDER_RE.findall(msg))
    return names


def check_dart_cjk(root: Path = ROOT) -> list[str]:
    lib_dir = root / 'app' / 'lib'
    if not lib_dir.is_dir():
        return []
    problems: list[str] = []
    for path in sorted(lib_dir.rglob('*.dart')):
        rel = path.relative_to(root).as_posix()
        if rel.startswith(('app/lib/l10n/', 'app/lib/src/rust/')) or rel.endswith('.g.dart'):
            continue
        raw = path.read_text(encoding='utf-8')
        for match in DART_COMMENT_AND_STRING_RE.finditer(raw):
            token = match.group(0)
            if token.startswith(('//', '/*')):
                continue
            if not HAN_RE.search(token):
                continue
            content = _strip_quotes(token)
            if (rel, content) in DART_CJK_ALLOWLIST:
                continue
            line = raw.count('\n', 0, match.start()) + 1
            problems.append(f'{rel}:{line}: 硬编码中文字符串字面量，请迁移到 app/lib/l10n/*.arb')
    return problems


def check_flutter_arb(root: Path = ROOT) -> list[str]:
    en_path = root / 'app' / 'lib' / 'l10n' / 'app_en.arb'
    zh_path = root / 'app' / 'lib' / 'l10n' / 'app_zh.arb'
    if not en_path.is_file() or not zh_path.is_file():
        return ['app/lib/l10n/: 缺少 app_en.arb 或 app_zh.arb']
    en_data = json.loads(en_path.read_text(encoding='utf-8'))
    zh_data = json.loads(zh_path.read_text(encoding='utf-8'))
    en_keys = {k for k in en_data if not k.startswith('@')}
    zh_keys = {k for k in zh_data if not k.startswith('@')}
    problems: list[str] = []

    for key in sorted(en_keys - zh_keys):
        problems.append(f'app/lib/l10n/app_zh.arb: 缺少键 {key}')
    for key in sorted(zh_keys - en_keys):
        problems.append(f'app/lib/l10n/app_en.arb: 缺少键 {key}')

    for key in sorted(en_keys & zh_keys):
        en_val = en_data[key]
        zh_val = zh_data[key]
        if not isinstance(en_val, str) or not en_val.strip():
            problems.append(f'app/lib/l10n/app_en.arb: 键 {key} 为空或非字符串')
            continue
        if not isinstance(zh_val, str) or not zh_val.strip():
            problems.append(f'app/lib/l10n/app_zh.arb: 键 {key} 为空或非字符串')
            continue
        if key not in ARB_EN_CJK_ALLOWLIST and HAN_RE.search(en_val):
            problems.append(f'app/lib/l10n/app_en.arb: 键 {key} 包含中文字符')
        en_ph = _extract_arb_placeholders(en_val)
        zh_ph = _extract_arb_placeholders(zh_val)
        if en_ph != zh_ph:
            problems.append(
                f'app/lib/l10n/: 键 {key} 占位符不一致 (en={sorted(en_ph)}, zh={sorted(zh_ph)})'
            )
        for term, msg in ARB_ZH_FORBIDDEN_TERMS:
            if term in zh_val:
                problems.append(f'app/lib/l10n/app_zh.arb: 键 {key} {msg}')
    return problems


def check_chrome_i18n(root: Path = ROOT) -> list[str]:
    ext_dir = root / 'extensions' / 'chrome'
    en_path = ext_dir / '_locales' / 'en' / 'messages.json'
    zh_path = ext_dir / '_locales' / 'zh_CN' / 'messages.json'
    if not en_path.is_file() or not zh_path.is_file():
        return ['extensions/chrome/_locales/: 缺少 en 或 zh_CN 的 messages.json']
    en_data = json.loads(en_path.read_text(encoding='utf-8'))
    zh_data = json.loads(zh_path.read_text(encoding='utf-8'))
    en_keys = set(en_data)
    zh_keys = set(zh_data)
    problems: list[str] = []

    for key in sorted(en_keys - zh_keys):
        problems.append(f'extensions/chrome/_locales/zh_CN/messages.json: 缺少键 {key}')
    for key in sorted(zh_keys - en_keys):
        problems.append(f'extensions/chrome/_locales/en/messages.json: 缺少键 {key}')

    for key in sorted(en_keys & zh_keys):
        en_entry = en_data[key]
        zh_entry = zh_data[key]
        en_msg = en_entry.get('message') if isinstance(en_entry, dict) else None
        zh_msg = zh_entry.get('message') if isinstance(zh_entry, dict) else None
        if not isinstance(en_msg, str) or not en_msg.strip():
            problems.append(f'extensions/chrome/_locales/en/messages.json: 键 {key} 为空')
            continue
        if not isinstance(zh_msg, str) or not zh_msg.strip():
            problems.append(f'extensions/chrome/_locales/zh_CN/messages.json: 键 {key} 为空')
            continue
        if HAN_RE.search(en_msg):
            problems.append(f'extensions/chrome/_locales/en/messages.json: 键 {key} 包含中文字符')
        en_ph = _extract_chrome_placeholders(en_entry)
        zh_ph = _extract_chrome_placeholders(zh_entry)
        if en_ph != zh_ph:
            problems.append(
                f'extensions/chrome/_locales/: 键 {key} 占位符不一致 (en={sorted(en_ph)}, zh_CN={sorted(zh_ph)})'
            )

    for path in sorted(ext_dir.rglob('*')):
        if not path.is_file():
            continue
        rel = path.relative_to(root).as_posix()
        parts = path.relative_to(ext_dir).parts
        if parts[0] in {'test', '_locales'}:
            continue
        if path.suffix in {'.js', '.mjs'}:
            raw = path.read_text(encoding='utf-8')
            for match in JS_COMMENT_AND_STRING_RE.finditer(raw):
                token = match.group(0)
                if token.startswith(('//', '/*')):
                    continue
                if HAN_RE.search(token):
                    line = raw.count('\n', 0, match.start()) + 1
                    problems.append(f'{rel}:{line}: Chrome 扩展运行代码不得硬编码中文，请迁移到 _locales/')
        elif path.suffix in {'.html', '.json'}:
            raw = path.read_text(encoding='utf-8')
            for idx, line_text in enumerate(raw.splitlines(), 1):
                if HAN_RE.search(line_text):
                    problems.append(f'{rel}:{idx}: Chrome 扩展文件不得硬编码中文，请迁移到 _locales/')
    return problems


def _read_android_keys(xml_path: Path) -> set[str]:
    tree = ET.parse(xml_path)
    return {
        elem.attrib['name']
        for elem in tree.getroot().findall('string')
        if 'name' in elem.attrib
    }


def check_android_strings(root: Path = ROOT) -> list[str]:
    en_path = root / 'app' / 'android' / 'app' / 'src' / 'main' / 'res' / 'values' / 'strings.xml'
    zh_path = root / 'app' / 'android' / 'app' / 'src' / 'main' / 'res' / 'values-zh' / 'strings.xml'
    if not en_path.is_file() or not zh_path.is_file():
        return ['app/android/app/src/main/res/: 缺少 values/strings.xml 或 values-zh/strings.xml']
    en_keys = _read_android_keys(en_path)
    zh_keys = _read_android_keys(zh_path)
    problems: list[str] = []
    for key in sorted(en_keys - zh_keys):
        problems.append(f'app/android/app/src/main/res/values-zh/strings.xml: 缺少键 {key}')
    for key in sorted(zh_keys - en_keys):
        problems.append(f'app/android/app/src/main/res/values/strings.xml: 缺少键 {key}')
    return problems


def _read_macos_strings_keys(path: Path) -> set[str]:
    keys: set[str] = set()
    for line in path.read_text(encoding='utf-8').splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith('//') or stripped.startswith('/*'):
            continue
        match = MACOS_STRINGS_LINE_RE.match(line)
        if match:
            keys.add(match.group(1))
    return keys


def check_macos_strings(root: Path = ROOT) -> list[str]:
    en_path = root / 'app' / 'macos' / 'Runner' / 'en.lproj' / 'Localizable.strings'
    zh_path = root / 'app' / 'macos' / 'Runner' / 'zh-Hans.lproj' / 'Localizable.strings'
    if not en_path.is_file() or not zh_path.is_file():
        return ['app/macos/Runner/: 缺少 en.lproj 或 zh-Hans.lproj 的 Localizable.strings']
    en_keys = _read_macos_strings_keys(en_path)
    zh_keys = _read_macos_strings_keys(zh_path)
    problems: list[str] = []
    for key in sorted(en_keys - zh_keys):
        problems.append(f'app/macos/Runner/zh-Hans.lproj/Localizable.strings: 缺少键 {key}')
    for key in sorted(zh_keys - en_keys):
        problems.append(f'app/macos/Runner/en.lproj/Localizable.strings: 缺少键 {key}')
    return problems


def check_all(root: Path = ROOT) -> list[str]:
    return [
        *check_dart_cjk(root),
        *check_flutter_arb(root),
        *check_chrome_i18n(root),
        *check_android_strings(root),
        *check_macos_strings(root),
    ]


def main() -> None:
    problems = check_all(ROOT)
    for problem in problems:
        print(problem)
    if problems:
        sys.exit(f'{len(problems)} 处国际化检查失败')
    print('i18n check ok')


if __name__ == '__main__':
    main()
