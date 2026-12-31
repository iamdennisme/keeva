#!/usr/bin/env python3
"""Mechanical First Principle, test-hygiene, secret-tracking, and doc integrity checks.
Usage: python3 -B tools/check_arch.py [repo-relative files ...]
The Rust contract tests remain authoritative for cross-platform dispatch parity.
"""
import json
import os
import re
import subprocess
import sys
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAGE_PORTS = frozenset({
    'app_settings.dart',
    'app_shell.dart',
    'native_menu.dart',
})
PAGE_NOTICE_LISTENERS = frozenset({
    'app/lib/pages/app_shell.dart',
})
RUST_LIB_API_IMPLS = frozenset({
    'app/test/app_settings_test.dart',
    'app/test/passkey_flow_test.dart',
    'app/test/support/access_fixture.dart',
})
FRB_SYNC_ALLOWLIST = frozenset({
    'access_view',
    'arm_auto_quick_unlock_for_autofill',
    'autofill_can_save_web_totp_bind',
    'autofill_cancel_web_passkey_create',
    'autofill_cancel_web_totp_bind',
    'autofill_dismiss_web_totp_bind',
    'autofill_view',
    'autofill_web_passkey_create_view',
    'autofill_web_totp_bind_view',
    'autotype_cancel',
    'autotype_dismiss',
    'autotype_settings_view',
    'autotype_view',
    'can_save_credential',
    'cancel_credential_save',
    'close_request_active',
    'credential_save_view',
    'decide_close',
    'detach_ui',
    'dismiss_credential_save',
    'draft_save_issue_blocks_save',
    'draft_save_issue_retryable',
    'fill_policies',
    'fill_policy_impact',
    'format_history_count',
    'format_history_size_mib',
    'generator_character_classes_all',
    'generator_character_classes_bits',
    'generator_character_classes_contains',
    'generator_character_classes_from_bits',
    'generator_character_classes_toggle',
    'generator_character_classes_validate',
    'generator_discard',
    'generator_generate_phrase',
    'group_fill_policy',
    'generator_generate_random',
    'generator_limits',
    'is_lan_http_webdav_url',
    'list_connections',
    'list_vault_backups',
    'lock_for_switch',
    'menu_execute',
    'menu_snapshot',
    'oauth_redirect_uris',
    'parse_history_count',
    'parse_history_size_mib',
    'passkey_cancel_create',
    'password_strength',
    'release_create_key_file',
    'remote_browse',
    'remote_error_for_unavailable',
    'report_activity',
    'report_auto_quick_unlock_input',
    'report_window_visibility',
    'request_close',
    'save_block_kind',
    'settings_projection',
    'update_state',
    'workspace_attachments',
    'workspace_begin_draft',
    'workspace_begin_draft_from_totp_candidate',
    'workspace_browse',
    'workspace_cancel_draft_totp_setup',
    'workspace_cancel_library_settings',
    'workspace_cancel_structure_preview',
    'workspace_clear_credential_key_file',
    'workspace_confirm_draft_totp_candidate',
    'workspace_discard_draft',
    'workspace_draft_groups',
    'workspace_entry',
    'workspace_fill_draft_password',
    'workspace_history',
    'workspace_history_entry',
    'workspace_history_reveal',
    'workspace_icon',
    'workspace_import_cancel',
    'workspace_library_settings',
    'workspace_open_website',
    'workspace_preview_draft_totp_manual',
    'workspace_preview_library_settings',
    'workspace_preview_structure',
    'workspace_read_totp',
    'workspace_read_totp_codes',
    'workspace_refresh_draft_totp_preview',
    'workspace_resume_draft',
    'workspace_reveal',
    'workspace_start',
    'workspace_structure_destinations',
    'workspace_structure_undo_state',
    'workspace_transfer_status',
    'workspace_update_draft',
    'workspace_validate_credentials_detail',
})
_CORE_PROCESS_ID_ALLOWLIST = frozenset({
    'crates/keeva_core/src/remote/cache.rs',
})
ANDROID_FILL_PORTS = frozenset({
    'app_settings.dart',
    'app_settings_sections.dart',
    'autofill_picker.dart',
    'autofill_settings.dart',
})
UI_CHANNEL_METHODS = frozenset({
    'closeWindow',
    'activateWindow',
    'windowInsets',
    'startWindowDrag',
    'performTitlebarDoubleClick',
    'performWindowControl',
    'setSecureInputActive',
    'setMenuItems',
    'setWindowPresentation',
    'mainViewId',
    'openSettingsView',
    'closeSettingsView',
})
ANDROID_FILL_METHODS = frozenset({
    'getSystemFillStatus',
    'openSystemFillSettings',
    'getPendingFillRequest',
    'completeFill',
    'cancelFill',
    'completePasskeyAssert',
    'completePasskeyCreate',
    'completeCredentialSave',
    'failPasskeyRequest',
})

DART_TEXT = (
    r"r'''[\s\S]*?'''|r\"\"\"[\s\S]*?\"\"\"|r'[^'\n]*'|r\"[^\"\n]*\"|"
    r"'''(?:\\.|(?!''').)*'''|\"\"\"(?:\\.|(?!\"\"\").)*\"\"\"|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\""
)
RUST_TEXT = r'r(?P<hashes>\#*)".*?"(?P=hashes)|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])\''
JS_TEXT = r"`(?:\\.|[^`\\])*`|'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\""
CPP_TEXT = (
    r'R"(?P<cpp_delim>[^ ()\\\t\r\n]{0,16})\([\s\S]*?\)(?P=cpp_delim)"'
    r'|"(?:\\.|[^"\\\n])*"'
    r"|(?<![0-9a-fA-F_])'(?:\\.|[^'\\\n])+'"
)
COMMENTS = r'//[^\n]*|/\*.*?\*/'
_MASK_DART = re.compile(DART_TEXT + '|' + COMMENTS, re.S)
_MASK_RUST = re.compile(RUST_TEXT + '|' + COMMENTS, re.S)
_MASK_JS = re.compile(JS_TEXT + '|' + COMMENTS, re.S)
_MASK_CPP = re.compile(CPP_TEXT + '|' + COMMENTS, re.S)
_TOML_COMMENT = re.compile(
    r"'''(?:\\.|(?!''').)*'''|\"\"\"(?:\\.|(?!\"\"\").)*\"\"\"|'[^'\n]*'|\"(?:\\.|[^\"\\\n])*\"|#[^\n]*",
    re.S,
)
IMPORT = re.compile(r'''\b(?:import|export)\s+['"]([^'"]+)['"]''')
CHANNEL_CALL = re.compile(
    r'''\binvoke(?:Map|List)?Method\s*(?:<[^;()]*>)?\s*\(\s*['"]([^'"]+)['"]''',
)
RUST_IGNORE = re.compile(r'#\s*\[\s*(?:ignore\b|cfg_attr\s*\([^\]]*\bignore\b)')
DART_SKIP = re.compile(r'\bskip\s*:')
DART_INTEGRATION_SKIP = re.compile(
    r'\bskip\s*:(?!\s*!Platform\.is(?:Android|MacOS|Windows|Linux)\s*[,)])',
)
SWIFT_SKIP = re.compile(r'\bXCTSkip(?:If|Unless)?\b')
KOTLIN_SKIP = re.compile(r'@\s*(?:org\.junit\.(?:jupiter\.api\.)?)?(?:Ignore|Disabled)\b')
JS_SKIP = re.compile(r'\b(?:test|it|describe)\s*\.\s*skip\b|[{(,]\s*skip\s*:\s*true\b')
CPP_SKIP = re.compile(r'\bGTEST_SKIP\b')
PYTHON_SKIP = re.compile(
    r'\bunittest\s*\.\s*(?:skip(?:If|Unless)?|expectedFailure)\b|\bself\s*\.\s*skipTest\b',
)
_LEGACY_SECURESTORE_MARKERS = re.compile(
    r'\b(?:KMS1|KLS1|KLENV001|KLSS|SecureStoreEnvelope)\b',
)
_LEGACY_DUAL_WINDOW_SYMBOLS = re.compile(
    r'\b(?:SecondaryFlutterWindow|HeldSecondaryWindows|settingsMain|openSettingsWindow|closeSecondaryWindows|windowArguments)\b'
    r'|\bCloseScope\s*::\s*SecondaryWindow\b',
)
_LEGACY_COMM_V1_SYMBOLS = re.compile(
    r'\b(?:state_seq|current_seq|take_ui_bootstrap|UiBootstrapView|UiUpdateView|UiDomainView|_seenSeqs|_seenSeqOrder|stateSeq|CommandResultView|EventView|SaveEventView|map_reply_event|dispatch_reply_wait)\b'
    r'|\b(?:widget\s*\.\s*)?host\s*\.\s*run\s*\(',
)
_LEGACY_UI_ATTACH_SYMBOLS = re.compile(
    r'\b(?:keeva_host_set_ui_attached|setUIAttached|SetUiAttached|NotifyUiAttached|ui_attached_reported_|ui_attached_notified_)\b',
)
_PLATFORM_CHANNEL_DETACH_FILES = frozenset({
    'app/macos/Runner/PlatformChannel.swift',
    'app/linux/runner/platform_channel.cc',
    'app/linux/runner/platform_channel.h',
    'app/windows/runner/platform_channel.cpp',
    'app/windows/runner/platform_channel.h',
})
_PLATFORM_CHANNEL_DETACH_SYMBOLS = re.compile(
    r'\b(?:keeva_host_detach_ui|detachUI|DetachUi)\b',
)
_CHROME_CLASSIFIER_REGEX = re.compile(
    r'/(?:[^/\n\\]|\\.)*\b(?:passwd|passcode|one[-_]?time[-_]?code|2fa|mfa|signin|sign[-_]?in|auth[-_]?code)\b(?:[^/\n\\]|\\.)*/[a-z]*'
    r'|\bnew\s+RegExp\s*\([^\n;]*(?:passwd|passcode|one[-_]?time[-_]?code|2fa|mfa|totp|password|username)'
    r'|\bconst\s+[A-Z0-9_]+(?:WORDS?|KEYWORDS?|HINTS?|CLASSIFIER|REGEX)[A-Z0-9_]*\s*=\s*(?:\[|new\s+Set\s*\(|/)',
    re.I,
)
_TARGET_PLATFORM_IOS = re.compile(r'\bTargetPlatform\s*\.\s*iOS\b')
_RUST_LIB_API_IMPL = re.compile(r'\bimplements\s+RustLibApi\b')
_HOST_NOTICES_LISTEN = re.compile(r'\bhost\s*\.\s*notices\s*\.\s*listen\b')
_PY_COMMENT = re.compile(
    r"r?'''[\s\S]*?'''|r?\"\"\"[\s\S]*?\"\"\"|r?'(?:\\.|[^'\\])*'|r?\"(?:\\.|[^\"\\])*\"|#[^\n]*",
    re.S,
)
_FRB_ATTR = re.compile(r'#\s*\[\s*(?:flutter_rust_bridge\s*::\s*)?frb(?:\s*\(([^)]*)\))?\s*\]')
_PUB_FN = re.compile(r'\bpub\s+(?:async\s+)?fn\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*\(')
_CORE_STD_FORBIDDEN = re.compile(
    r'\bstd\s*::\s*(?:os|env|process|net)\b|\buse\s+std\s*::\s*\{[^}]*\b(?:os|env|process|net)\b',
)
_CORE_CFG_FORBIDDEN = re.compile(
    r'#\s*\[\s*cfg(?:_attr)?\s*\([^\]]*\b(?:target_os|target_arch|target_family|target_env|target_pointer_width|target_vendor|target_endian)\b',
)
ARCH_PATHS = (
    'app/lib/main.dart',
    'app/lib/host/',
    'app/lib/pages/',
    'app/lib/ui/',
    'app/lib/platform/',
    'app/lib/theme/',
    'app/test/',
    'app/test_shots/',
    'app/integration_test/',
    'crates/',
    'tests/interop/',
    'app/macos/',
    'app/android/app/src/main/kotlin/',
    'app/android/app/src/main/java/',
    'app/android/app/src/test/',
    'app/windows/runner/',
    'app/windows/native_messaging_host/',
    'app/windows/tests/',
    'app/linux/runner/',
    'app/linux/native_messaging_host/',
    'app/linux/tests/',
    'extensions/chrome/',
    'vendor/keepass/',
)
FORBIDDEN_SECRET_SUFFIXES = frozenset({
    '.p12', '.pfx', '.jks', '.keystore', '.pem', '.mobileprovision',
    '.cer', '.crt', '.spc', '.pvk',
})
FORBIDDEN_VAULT_SUFFIXES = frozenset({'.kdbx', '.keyx', '.key'})
SENSITIVE_OUTSIDE_SUFFIXES = FORBIDDEN_SECRET_SUFFIXES | FORBIDDEN_VAULT_SUFFIXES
FORBIDDEN_SECRET_NAMES = frozenset({
    'key.properties',
    'LocalSigning.xcconfig',
})
_FORBIDDEN_SECRET_NAMES_LOWER = frozenset(name.lower() for name in FORBIDDEN_SECRET_NAMES)
LOCAL_SECRET_SAMPLES = (
    '.env',
    '.env.local',
    '.signing.env',
    '.signing.env.local',
    'key.properties',
    'LocalSigning.xcconfig',
)
FENCED_CODE = re.compile(
    r'^[ \t]*(`{3,}|~{3,})[^\n]*\n.*?(?:^[ \t]*\1[ \t]*(?=\n|$)|\Z)',
    re.M | re.S,
)
INLINE_CODE = re.compile(r'(`+)(?!`)(.*?)(?<!`)\1(?!`)', re.S)
HTML_COMMENT = re.compile(r'<!--.*?-->', re.S)
MD_LINK = re.compile(r'\[[^\[\]\n]*\]\(([^)\n]+)\)')
URI_SCHEME = re.compile(r'^[a-zA-Z][a-zA-Z0-9+.-]*:')


def _blank_preserving_newlines(value):
    if '\n' not in value:
        return ' ' * len(value)
    return '\n'.join(' ' * len(part) for part in value.split('\n'))


def mask(text, *, rust=False, js=False, cpp=False, strings=True):
    """Keep offsets/newlines; remove comments, optionally string/char literals."""
    pattern = _MASK_RUST if rust else (_MASK_JS if js else (_MASK_CPP if cpp else _MASK_DART))

    def replace(match):
        value = match[0]
        if not strings and not value.startswith(('//', '/*')):
            return value
        return _blank_preserving_newlines(value)

    return pattern.sub(replace, text)


def _mask_toml_comments(raw):
    return _TOML_COMMENT.sub(
        lambda m: _blank_preserving_newlines(m[0]) if m[0].startswith('#') else m[0],
        raw,
    )


def _platform_import_target(name):
    match = re.search(r'(?:^|/)platform/(.+)$', name)
    return match[1] if match else None


def _forbidden_toml_dep_pattern(crates):
    alt = '|'.join(map(re.escape, crates))
    return re.compile(
        rf'^\s*(?:'
        rf'(?:{alt})\s*[=.]'
        rf'|\[[^\]]*\b(?:{alt})\b[^\]]*\]'
        rf'|[^\n]*?(?:\bpackage\s*=\s*[\'"](?:{alt})[\'"]|\bpath\s*=\s*[\'"][^\'"\n]*\b(?:{alt})(?:/|[\'"]))'
        rf')',
        re.M,
    )


_CORE_FORBIDDEN_TOML = _forbidden_toml_dep_pattern(
    ('keeva_facade', 'flutter_rust_bridge', 'ureq', 'rustls'),
)
_PLATFORM_FORBIDDEN_TOML = _forbidden_toml_dep_pattern(
    ('keeva_core', 'keeva_facade', 'flutter_rust_bridge', 'ureq', 'rustls', 'keepass'),
)


def is_local_secret_name(name):
    lower = name.lower()
    if lower == '.env' or (lower.startswith('.env.') and lower != '.env.example'):
        return True
    if lower == '.signing.env' or (lower.startswith('.signing.env.') and lower != '.signing.env.example'):
        return True
    return lower in _FORBIDDEN_SECRET_NAMES_LOWER


def is_forbidden_tracked_secret(rel_posix):
    """Return diagnostic message if rel_posix is a secret or unauthorized vault."""
    name = Path(rel_posix).name
    lower = name.lower()
    suffix = Path(rel_posix).suffix.lower()
    if lower == '.env' or (lower.startswith('.env.') and lower != '.env.example'):
        return '仓库禁止追踪 .env 本机环境变量文件；请移出暂存区并仅保留 .env.example 模板'
    if lower == '.signing.env' or (lower.startswith('.signing.env.') and lower != '.signing.env.example'):
        return '仓库禁止追踪 .signing.env 签名配置文件；请移出暂存区并仅保留 .signing.env.example 模板'
    if lower in _FORBIDDEN_SECRET_NAMES_LOWER:
        return f'仓库禁止追踪本机签名配置 {name}；请将其保存在 gitignore 忽略项或仓库外'
    if suffix in FORBIDDEN_SECRET_SUFFIXES:
        return f'仓库禁止追踪证书或私钥文件（*{suffix}）；请移至仓库外 ~/.signing/ 并从 Git 移除'
    if suffix in FORBIDDEN_VAULT_SUFFIXES and not rel_posix.startswith('test-vaults/'):
        return f'test-vaults/ 外禁止存放或追踪密码库/密钥文件（*{suffix}）；合成测试样本仅限 test-vaults/'
    return None


def test_skip_rule(rel_posix):
    """Return (pattern, mask_kwargs, keywords, message) if rel_posix is subject to zero-skip checks."""
    posix = Path(rel_posix).as_posix()
    suffix = Path(posix).suffix.lower()
    if suffix == '.rs':
        return (
            RUST_IGNORE,
            {'rust': True},
            ('ignore',),
            '禁止使用 #[ignore] 或 #[cfg_attr(..., ignore)] 挂起 Rust 测试；请直接修复或删除失效测试（AGENTS.md）',
        )
    if suffix == '.dart' and (
        posix.startswith(('app/test/', 'test/', 'app/test_shots/', 'test_shots/', 'app/integration_test/', 'integration_test/'))
        or '/test/' in posix
        or '/test_shots/' in posix
        or '/integration_test/' in posix
    ):
        is_integration = posix.startswith(('app/integration_test/', 'integration_test/')) or '/integration_test/' in posix
        return (
            DART_INTEGRATION_SKIP if is_integration else DART_SKIP,
            {},
            ('skip',),
            '禁止在 Dart 测试中使用 skip: 跳过用例；请直接修复测试或删除退役功能测试',
        )
    if suffix == '.swift':
        return (
            SWIFT_SKIP,
            {},
            ('XCTSkip',),
            '禁止在 Swift 测试中使用 XCTSkip 跳过用例；请使用隔离合成 fixture 直接修复测试',
        )
    if suffix == '.kt' and (
        posix.startswith('app/android/app/src/test/')
        or '/test/' in posix
        or posix.endswith('Test.kt')
    ):
        return (
            KOTLIN_SKIP,
            {},
            ('Ignore', 'Disabled'),
            '禁止在 Kotlin 测试中使用 @Ignore 或 @Disabled 跳过用例；请直接修复合约测试',
        )
    if posix.endswith(('.test.mjs', '.test.js')) or (
        'extensions/chrome/test/' in posix and suffix in {'.mjs', '.js'}
    ):
        return (
            JS_SKIP,
            {'js': True},
            ('skip',),
            '禁止在扩展测试中使用 test.skip / it.skip / describe.skip / { skip: true }；请直接修复或删除失效测试',
        )
    if suffix in {'.cpp', '.cc', '.cxx'} and posix.startswith(('app/windows/tests/', 'app/linux/tests/')):
        return (
            CPP_SKIP,
            {'cpp': True},
            ('GTEST_SKIP',),
            '禁止在原生 C++ 测试中使用 GTEST_SKIP 跳过用例；请直接修复或删除失效测试',
        )
    return None


def count_test_skips(rel_posix, raw):
    """Count active (uncommented, unquoted) test skip/ignore markers in raw source."""
    rule = test_skip_rule(rel_posix)
    if rule is None:
        return 0
    pattern, mask_kwargs, keywords, _ = rule
    if not any(kw in raw for kw in keywords):
        return 0
    return len(pattern.findall(mask(raw, **mask_kwargs)))


def _mask_python_code(raw):
    return _PY_COMMENT.sub(lambda m: _blank_preserving_newlines(m[0]), raw)


def _is_production_code(relative):
    posix = Path(relative).as_posix()
    name = Path(posix).name
    if posix.startswith('crates/'):
        return posix.endswith('.rs') and '/tests/' not in posix and name != 'tests.rs'
    if posix.startswith('app/lib/'):
        return posix.endswith('.dart') and not posix.startswith('app/lib/src/rust/')
    if posix.startswith('app/macos/'):
        return (
            posix.endswith(('.swift', '.m', '.mm', '.h'))
            and not any(seg in posix for seg in ('Tests/', 'RunnerTests/', 'PlatformContractsTests/'))
        )
    if posix.startswith('app/windows/'):
        return (
            posix.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx'))
            and not posix.startswith('app/windows/tests/')
        )
    if posix.startswith('app/linux/'):
        return (
            posix.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c'))
            and not posix.startswith('app/linux/tests/')
        )
    if posix.startswith('app/android/app/src/main/'):
        return posix.endswith(('.kt', '.java'))
    return False


def _is_allowed_python_os_skip(relative, raw, match):
    posix = Path(relative).as_posix()
    line_start = raw.rfind('\n', 0, match.start()) + 1
    line_end = raw.find('\n', match.end())
    line = raw[line_start:len(raw) if line_end < 0 else line_end].strip()
    if (
        posix.endswith('tools/tests/test_check_macos_installer.py')
        and line.startswith("@unittest.skipUnless(sys.platform == 'darwin',")
    ):
        return True
    if posix.endswith('tools/tests/test_check_linux_installer.py') and line == "self.skipTest('POSIX shell required')":
        prev_nl = raw.rfind('\n', 0, max(0, line_start - 1))
        prev_line = raw[prev_nl + 1:line_start].strip()
        if prev_line == "if os.name == 'nt':":
            return True
    return False


def _production_rust(raw, *, strings=True):
    """Preserve locations while excluding items guarded by exactly cfg(test)."""
    code = mask(raw, rust=True, strings=strings)
    chars = list(code)
    for attribute in re.finditer(r'#\s*\[\s*cfg\s*\(\s*test\s*\)\s*\]', code):
        opening = code.find('{', attribute.end())
        semicolon = code.find(';', attribute.end())
        if semicolon >= 0 and (opening < 0 or semicolon < opening):
            end = semicolon + 1
        elif opening >= 0:
            depth = 1
            end = opening + 1
            while end < len(code) and depth:
                depth += (code[end] == '{') - (code[end] == '}')
                end += 1
        else:
            continue
        chars[attribute.start():end] = _blank_preserving_newlines(code[attribute.start():end])
    return ''.join(chars)


def check_source(relative, raw):
    """Check one source without accessing vaults or parsing decrypted data."""
    problems = []

    def report(pos, message):
        problems.append(f'{relative}:{raw.count(chr(10), 0, pos) + 1}: {message}')

    if (
        relative.startswith('app/')
        and relative.endswith('.dart')
        and not relative.startswith('app/lib/l10n/generated/')
        and not relative.startswith('app/lib/src/rust/')
    ):
        for match in IMPORT.finditer(mask(raw, strings=False)):
            name = match[1]
            if name in {'package:flutter/material.dart', 'package:flutter/cupertino.dart'}:
                report(
                    match.start(),
                    'Keeva 统一使用 package:material_ui/material_ui.dart，禁止导入旧版 Flutter SDK 的 material.dart / cupertino.dart（会导致 MaterialLocalizations 等 InheritedWidget 类型分裂）',
                )
            elif name.startswith('package:flutter_localizations/'):
                report(
                    match.start(),
                    '禁止直接导入 package:flutter_localizations/；本地化委托统一使用 app/lib/l10n/l10n.dart 导出的 kAppLocalizationsDelegates（基于 material_ui）',
                )
        if 'localizationsDelegates' in raw:
            masked_l10n = mask(raw)
            for match in re.finditer(r'\bAppLocalizations\s*\.\s*localizationsDelegates\b', masked_l10n):
                report(
                    match.start(),
                    '禁止直接使用 AppLocalizations.localizationsDelegates（其内部绑定旧版 flutter_localizations，在非英文 locale 下会导致 material_ui TextField 红屏）；请改用 kAppLocalizationsDelegates（测试中使用 kTestLocalizationsDelegates）',
                )

    if relative.startswith('app/lib/pages/') and relative.endswith('.dart'):
        is_top_page = relative == 'app/lib/pages/' + Path(relative).name
        page_name = Path(relative).name
        for match in IMPORT.finditer(mask(raw, strings=False)):
            name = match[1]
            if name == 'dart:io':
                report(match.start(), '页面不得直接使用 dart:io；文件与系统交互统一走 keeva_facade 或已登记的 platform 端口')
            elif name == 'dart:ffi':
                report(match.start(), '页面不得直接使用 dart:ffi；统一通过 app/lib/src/rust/ 的 FRB 门面接口调用 Rust')
            elif name.startswith('package:http/'):
                report(match.start(), '页面不得使用 package:http/；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')
            plat = _platform_import_target(name)
            if plat == 'platform_channel.dart':
                if not is_top_page:
                    report(match.start(), '平台端口 platform_channel.dart 仅允许已登记的 app/lib/pages/ 顶层页面导入；请由顶层协调页转发或下沉到 keeva_facade')
                elif page_name not in PAGE_PORTS:
                    report(match.start(), '新增 platform_channel.dart 页面消费者须先审查归属层并登记到 check_arch.py PAGE_PORTS（优先下沉到 keeva_facade）')
            elif plat == 'android_fill_bridge.dart':
                if not is_top_page:
                    report(match.start(), '系统填充端口 android_fill_bridge.dart 仅允许已登记的 app/lib/pages/ 顶层页面导入；请由顶层页面注入控制器或状态')
                elif page_name not in ANDROID_FILL_PORTS:
                    report(match.start(), '新增 android_fill_bridge.dart 页面消费者须先审查归属层并登记到 check_arch.py ANDROID_FILL_PORTS')
            elif plat is not None:
                report(match.start(), '页面禁止导入未登记的 platform/ 文件；仅允许白名单顶层页面导入 platform_channel.dart 或 android_fill_bridge.dart')
        if any(k in raw for k in ('MethodChannel', 'EventChannel', 'BasicMessageChannel', 'HttpClient')):
            masked_dart = mask(raw)
            for match in re.finditer(r'\b(?:MethodChannel|EventChannel|BasicMessageChannel)\b', masked_dart):
                report(match.start(), '页面不得直接声明或使用原生通道（MethodChannel/EventChannel/BasicMessageChannel）；统一通过 app/lib/platform/ 薄代理转发')
            for match in re.finditer(r'\bHttpClient\b', masked_dart):
                report(match.start(), '页面不得直接使用 HttpClient；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')
        if 'notices' in raw and 'listen' in raw and relative not in PAGE_NOTICE_LISTENERS:
            for match in _HOST_NOTICES_LISTEN.finditer(mask(raw)):
                report(match.start(), '页面不得直接调用 host.notices.listen；请使用已登记的全局通知宿主或将监听登记到 check_arch.py PAGE_NOTICE_LISTENERS')

    if relative.startswith('app/lib/ui/') and relative.endswith('.dart'):
        for match in IMPORT.finditer(mask(raw, strings=False)):
            name = match[1]
            if name == 'dart:io':
                report(match.start(), '共享 UI 组件不得使用 dart:io；平台与窗口状态由调用方或 KUi 传入')
            elif name == 'dart:ffi':
                report(match.start(), '共享 UI 组件不得使用 dart:ffi；业务逻辑与 FFI 统一归属 keeva_facade')
            elif name.startswith('package:http/'):
                report(match.start(), '共享 UI 组件不得使用 package:http/；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')
            plat = _platform_import_target(name)
            if plat is not None and not (relative == 'app/lib/ui/src/k_chrome.dart' and plat == 'platform_channel.dart'):
                report(match.start(), '共享 UI 组件禁止导入 platform/（仅允许 app/lib/ui/src/k_chrome.dart 导入 platform_channel.dart）；请由外层页面传入回调或状态')
        if any(k in raw for k in ('MethodChannel', 'EventChannel', 'BasicMessageChannel', 'HttpClient')):
            masked_ui = mask(raw)
            for match in re.finditer(r'\b(?:MethodChannel|EventChannel|BasicMessageChannel)\b', masked_ui):
                report(match.start(), '共享 UI 组件不得直接声明或使用原生通道；统一通过外层宿主或 k_chrome.dart 已登记端口交互')
            for match in re.finditer(r'\bHttpClient\b', masked_ui):
                report(match.start(), '共享 UI 组件不得使用 HttpClient；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')

    if (
        relative.startswith('app/lib/')
        and relative.endswith('.dart')
        and not relative.startswith(('app/lib/pages/', 'app/lib/ui/', 'app/lib/src/rust/'))
        and not relative.endswith('.g.dart')
    ):
        allow_dart_io = relative == 'app/lib/main.dart'
        allow_channels = relative in {
            'app/lib/platform/platform_channel.dart',
            'app/lib/platform/android_fill_bridge.dart',
        }
        if 'package:http/' in raw or (not allow_dart_io and 'dart:io' in raw) or 'dart:ffi' in raw:
            for match in IMPORT.finditer(mask(raw, strings=False)):
                name = match[1]
                if name.startswith('package:http/'):
                    report(match.start(), 'app/lib/ 不得使用 package:http/；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')
                elif name == 'dart:io' and not allow_dart_io:
                    report(match.start(), 'app/lib/ 中仅 app/lib/main.dart 允许导入 dart:io（用于加载动态库）；系统交互统一走 keeva_facade 或已登记端口')
                elif name == 'dart:ffi':
                    report(match.start(), 'app/lib/src/rust/ 外不得直接使用 dart:ffi；统一通过 FRB 门面接口调用 Rust')
        if (
            'HttpClient' in raw
            or (not allow_channels and any(k in raw for k in ('MethodChannel', 'EventChannel', 'BasicMessageChannel')))
        ):
            masked_lib = mask(raw)
            if not allow_channels:
                for match in re.finditer(r'\b(?:MethodChannel|EventChannel|BasicMessageChannel)\b', masked_lib):
                    report(match.start(), '原生通道（MethodChannel/EventChannel/BasicMessageChannel）仅允许在 app/lib/platform/platform_channel.dart 与 android_fill_bridge.dart 中声明')
            for match in re.finditer(r'\bHttpClient\b', masked_lib):
                report(match.start(), 'app/lib/ 不得直接使用 HttpClient；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')

    rust_masked = None
    if relative.startswith('crates/keeva_core/src/') and relative.endswith('.rs'):
        is_test_file = Path(relative).name == 'tests.rs' or '/tests/' in relative
        if any(k in raw for k in ('unsafe', 'target_')):
            rust_masked = mask(raw, rust=True)
            for match in re.finditer(r'\bunsafe\b', rust_masked):
                report(match.start(), 'Rust Core 不得包含 unsafe；请改用安全抽象，FFI 边界仅限 keeva_facade')
            for match in _CORE_CFG_FORBIDDEN.finditer(rust_masked):
                report(match.start(), 'Rust Core 不得按平台或架构（target_*）拆分业务；平台差异通过 keeva_platform 原子能力抽象')
        if not is_test_file and any(k in raw for k in ('fs', 'unix', 'windows', 'os', 'env', 'process', 'net')):
            prod_rust = _production_rust(raw)
            for match in re.finditer(r'\bstd\s*::\s*fs\b|\buse\s+std\s*::\s*\{[^}]*\bfs\b', prod_rust):
                report(match.start(), 'Rust Core 生产代码不得使用 std::fs；文件 I/O 统一通过 keeva_platform Effect 派发（纯路径拼接可保留 std::path）')
            for match in _CORE_STD_FORBIDDEN.finditer(prod_rust):
                if relative in _CORE_PROCESS_ID_ALLOWLIST:
                    tail = prod_rust[match.start():]
                    if re.match(r'^std\s*::\s*process\s*::\s*id\s*\(\s*\)', tail):
                        continue
                report(match.start(), 'Rust Core 生产代码不得使用 std::os / std::env / std::process / std::net；系统交互统一通过 keeva_platform 抽象')
            for match in re.finditer(r'#\s*\[\s*cfg(?:_attr)?\s*\([^\]]*\b(?:unix|windows)\b', prod_rust):
                report(match.start(), 'Rust Core 生产代码不得使用 #[cfg(unix/windows)] 或 #[cfg_attr(unix/windows, ...)]；平台差异通过 keeva_platform 原子能力抽象')

    if relative == 'crates/keeva_core/Cargo.toml':
        toml_code = _mask_toml_comments(raw)
        for match in _CORE_FORBIDDEN_TOML.finditer(toml_code):
            report(match.start(), 'Rust Core 不得反向依赖 UI 门面（keeva_facade）、FRB 或网络库（ureq/rustls）；保持单向依赖 keeva_facade -> keeva_core')

    if relative.startswith('crates/keeva_platform/src/') and relative.endswith('.rs'):
        if any(k in raw for k in ('unsafe', 'keeva_core', 'keeva_facade', 'flutter_rust_bridge', 'ureq', 'rustls')):
            rust_masked = mask(raw, rust=True)
            for match in re.finditer(r'\bunsafe\b', rust_masked):
                report(match.start(), 'keeva_platform 不得包含 unsafe；它只声明安全类型的平台原子能力与契约')
            for match in re.finditer(r'\b(?:keeva_core|keeva_facade|flutter_rust_bridge|ureq|rustls)\b', rust_masked):
                report(match.start(), 'keeva_platform 不得反向依赖 keeva_core、keeva_facade、flutter_rust_bridge 或网络库（ureq/rustls）；保持底层纯契约零业务依赖')

    if relative == 'crates/keeva_platform/Cargo.toml':
        toml_code = _mask_toml_comments(raw)
        for match in _PLATFORM_FORBIDDEN_TOML.finditer(toml_code):
            report(match.start(), 'keeva_platform Cargo.toml 不得依赖 keeva_core、keeva_facade、flutter_rust_bridge、ureq、rustls 或 keepass；业务与网络传输统一放上层 crate')

    if (
        relative.startswith(('app/macos/Runner/', 'app/macos/Helper/'))
        and relative.endswith(('.swift', '.m', '.mm'))
        and 'URLSession' in raw
    ):
        for match in re.finditer(r'\bURLSession\b', mask(raw, cpp=relative.endswith(('.m', '.mm')))):
            report(match.start(), 'macOS 原生层禁止使用 URLSession；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')

    if relative == 'app/macos/Runner/AppDelegate.swift' and (
        'applicationDidFinishLaunching' in raw or 'applicationWillTerminate' in raw
    ):
        for match in re.finditer(
            r'\bsuper\s*\.\s*(?:applicationDidFinishLaunching|applicationWillTerminate)\s*\(',
            mask(raw),
        ):
            report(match.start(), 'FlutterAppDelegate 未实现 applicationDidFinishLaunching 或 applicationWillTerminate；调用 super 会抛异常并中断系统事件观察者注册')

    if (
        relative.startswith(('app/android/app/src/main/kotlin/', 'app/android/app/src/main/java/'))
        and relative.endswith(('.kt', '.java'))
        and any(
            k in raw
            for k in (
                'HttpURLConnection',
                'OkHttpClient',
                'okhttp3',
                'openConnection',
                'java.net.http',
                'Ktor',
                'Volley',
                'io.ktor',
                'android.volley',
            )
        )
    ):
        for match in re.finditer(
            r'\b(?:okhttp3(?:\.OkHttpClient)?|HttpURLConnection|OkHttpClient'
            r'|openConnection|java\.net\.http|io\.ktor|Ktor'
            r'|com\.android\.volley(?:\.toolbox\.Volley)?|android\.volley(?:\.toolbox\.Volley)?|Volley)\b',
            mask(raw),
        ):
            report(match.start(), 'Android 原生层禁止使用 HttpURLConnection / OkHttpClient / okhttp3 / openConnection / java.net.http / Ktor / Volley；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')

    if (
        relative.startswith(('app/windows/runner/', 'app/windows/native_messaging_host/', 'app/windows/tests/'))
        and relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx'))
        and any(
            k in raw
            for k in (
                'WinHttp',
                'InternetOpen',
                'InternetConnect',
                'HttpOpenRequest',
                'HttpSendRequest',
                'URLDownloadTo',
                'IXMLHTTPRequest',
                'Windows::Web::Http',
            )
        )
    ):
        for match in re.finditer(
            r'\b(?:WinHttp(?:Open|Connect|OpenRequest|SendRequest|ReceiveResponse|GetProxyForUrl)'
            r'|InternetOpen(?:Url)?[AW]?|InternetConnect[AW]?'
            r'|HttpOpenRequest[AW]?|HttpSendRequest[AW]?'
            r'|URLDownloadTo(?:File|CacheFile)[AW]?|IXMLHTTPRequest[23]?|Windows::Web::Http)\b',
            mask(raw, cpp=True),
        ):
            report(match.start(), 'Windows 原生层禁止私接 WinHTTP / WinINet / URLDownloadToFile 等网络请求；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')

    if (
        relative.startswith(('app/linux/runner/', 'app/linux/native_messaging_host/', 'app/linux/tests/'))
        and relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c'))
        and any(
            k in raw
            for k in (
                'curl_',
                'curl/curl.h',
                'SoupSession',
                'soup_session',
                'libsoup/',
                'GSocketClient',
                'g_socket_client_',
                'GNetworkAddress',
                'g_network_address_',
            )
        )
    ):
        # Note: bare #include <gio/gio.h> is allowed for GFile/GSettings/GDBus; ban GIO HTTP/socket client APIs.
        for match in re.finditer(
            r'\b(?:curl_[A-Za-z0-9_]+|SoupSession|soup_session[A-Za-z0-9_]*'
            r'|GSocketClient|g_socket_client_[A-Za-z0-9_]+'
            r'|GNetworkAddress|g_network_address_[A-Za-z0-9_]+)\b'
            r'|curl/curl\.h|libsoup/',
            mask(raw, cpp=True),
        ):
            report(match.start(), 'Linux 原生层禁止私接 libcurl / libsoup / GIO Socket 网络请求；网络传输统一走 keeva_facade 共享 Rust HTTPS 传输层')

    if (
        relative.startswith('extensions/chrome/')
        and not relative.startswith('extensions/chrome/test/')
        and relative.endswith(('.js', '.mjs'))
    ):
        js_no_strings = None
        js_with_strings = None
        if 'console' in raw:
            js_no_strings = mask(raw, js=True)
            for match in re.finditer(r'\bconsole\s*\.\s*(?:log|debug|info|warn|error)\b', js_no_strings):
                report(match.start(), 'Chrome 扩展源码禁止调用 console.log/debug/info/warn/error，防止控制台泄露字段或配对数据；请移除调试日志或返回结构化错误')
        if 'BarcodeDetector' in raw:
            js_no_strings = js_no_strings if js_no_strings is not None else mask(raw, js=True)
            for match in re.finditer(r'\bBarcodeDetector\b', js_no_strings):
                report(match.start(), 'Chrome 扩展源码禁止使用 BarcodeDetector；二维码探测统一走 Rust WASM 通道')
        if 'attributeFilter' in raw:
            js_with_strings = mask(raw, js=True, strings=False)
            for af_match in re.finditer(r'\battributeFilter\s*:\s*\[([^\]]*)\]', js_with_strings, re.S):
                for bad_attr in re.finditer(r"""['"](?:style|class)['"]""", af_match[1]):
                    report(
                        af_match.start(1) + bad_attr.start(),
                        'MutationObserver attributeFilter 禁止监听 style 或 class，避免高频重排卡顿',
                    )
        if not relative.endswith('.g.js'):
            js_with_strings = js_with_strings if js_with_strings is not None else mask(raw, js=True, strings=False)
            for match in _CHROME_CLASSIFIER_REGEX.finditer(js_with_strings):
                report(match.start(), 'Chrome 扩展源码禁止重复实现表单字段分类正则/词表；分类逻辑统一归属 Rust WASM')

    if relative in {
        'crates/keeva_core/Cargo.toml',
        'crates/keeva_facade/Cargo.toml',
        'crates/keeva_platform/Cargo.toml',
        'crates/keeva_native_host/Cargo.toml',
        'crates/keeva_installer/Cargo.toml',
    }:
        for match in re.finditer(r'^\s*\[\s*features\s*\]', _mask_toml_comments(raw), re.M):
            report(match.start(), '生产 crate 禁止新增 [features] 产品开关；合成 fixture 放测试代码，不扩展生产 feature 表面')

    if (
        relative.startswith(('app/lib/', 'app/test/', 'app/test_shots/', 'app/integration_test/'))
        and relative.endswith('.dart')
        and not relative.startswith('app/lib/src/rust/')
        and 'TargetPlatform' in raw
    ):
        for match in _TARGET_PLATFORM_IOS.finditer(mask(raw)):
            report(match.start(), 'Keeva 不支持 iOS；禁止引用 TargetPlatform.iOS')

    if (
        relative.startswith('app/test/')
        and relative.endswith('.dart')
        and 'RustLibApi' in raw
        and relative not in RUST_LIB_API_IMPLS
    ):
        for match in _RUST_LIB_API_IMPL.finditer(mask(raw)):
            report(match.start(), 'app/test/ 禁止新增 implements RustLibApi 伪造实现；优先复用现有 fixture 或真实 Rust E2E')

    if _is_production_code(relative):
        if any(k in raw for k in ('KMS1', 'KLS1', 'KLENV001', 'KLSS', 'SecureStoreEnvelope')):
            prod_text = (
                _production_rust(raw, strings=False)
                if relative.endswith('.rs')
                else mask(raw, cpp=relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c', '.m', '.mm')), strings=False)
            )
            for match in _LEGACY_SECURESTORE_MARKERS.finditer(prod_text):
                report(match.start(), f'生产代码禁止残留旧版 SecureStore 信封标记 {match[0]}；统一使用 Rust AES-256-GCM + AAD 封装')
        if any(k in raw for k in ('SecondaryFlutterWindow', 'HeldSecondaryWindows', 'settingsMain', 'openSettingsWindow', 'closeSecondaryWindows', 'SecondaryWindow', 'windowArguments')):
            prod_text = (
                _production_rust(raw, strings=False)
                if relative.endswith('.rs')
                else mask(raw, cpp=relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c', '.m', '.mm')), strings=False)
            )
            for match in _LEGACY_DUAL_WINDOW_SYMBOLS.finditer(prod_text):
                report(match.start(), f'生产代码禁止残留已删除的双窗口设置符号 {match[0]}；设置页统一在主窗口内渲染')
        if any(k in raw for k in ('state_seq', 'current_seq', 'take_ui_bootstrap', 'UiBootstrapView', 'UiUpdateView', 'UiDomainView', '_seenSeqs', '_seenSeqOrder', 'stateSeq', 'CommandResultView', 'EventView', 'SaveEventView', 'map_reply_event', 'dispatch_reply_wait')) or ('host' in raw and 'run' in raw):
            prod_text = (
                _production_rust(raw, strings=False)
                if relative.endswith('.rs')
                else mask(raw, cpp=relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c', '.m', '.mm')), strings=False)
            )
            for match in _LEGACY_COMM_V1_SYMBOLS.finditer(prod_text):
                report(match.start(), f'生产代码禁止重新引入已删除的通信层 v1 符号 {match[0]}；统一使用 DomainRevisions + GlobalNoticeView 推流与类型化命令返回值')
        if any(k in raw for k in ('keeva_host_set_ui_attached', 'setUIAttached', 'SetUiAttached', 'NotifyUiAttached', 'ui_attached_reported_', 'ui_attached_notified_')):
            prod_text = (
                _production_rust(raw, strings=False)
                if relative.endswith('.rs')
                else mask(raw, cpp=relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c', '.m', '.mm')), strings=False)
            )
            for match in _LEGACY_UI_ATTACH_SYMBOLS.finditer(prod_text):
                report(match.start(), f'生产代码禁止重新引入已删除的假对称 UI 挂载符号 {match[0]}；挂载仅由 FRB attach_ui 负责，桌面宿主仅在隐藏或销毁引擎时调用单向 keeva_host_detach_ui')
        if relative in _PLATFORM_CHANNEL_DETACH_FILES and any(k in raw for k in ('keeva_host_detach_ui', 'detachUI', 'DetachUi')):
            prod_text = mask(raw, cpp=relative.endswith(('.h', '.hpp', '.hxx', '.cpp', '.cc', '.cxx', '.c', '.m', '.mm')), strings=False)
            for match in _PLATFORM_CHANNEL_DETACH_SYMBOLS.finditer(prod_text):
                report(match.start(), f'PlatformChannel 禁止引用 {match[0]}；keeva/ui/events 与 UiSubscriptionHub 生命周期必须完全解耦')

    if relative.startswith('tools/tests/') and relative.endswith('.py') and ('skip' in raw or 'expectedFailure' in raw):
        py_code = _mask_python_code(raw)
        for match in PYTHON_SKIP.finditer(py_code):
            if _is_allowed_python_os_skip(relative, raw, match):
                continue
            report(match.start(), '禁止在 tools/tests/ 中使用 unittest.skip* / expectedFailure / self.skipTest 跳过测试；请直接修复或删除失效用例')

    if (
        relative.startswith(('crates/keeva_core/src/', 'crates/keeva_facade/src/'))
        and relative.endswith('.rs')
        and ('danger_accept_invalid_' in raw or 'dangerous' in raw)
    ):
        for match in re.finditer(
            r'\bdanger_accept_invalid_(?:certs|hostnames)\s*\(|\.\s*dangerous\s*\(',
            _production_rust(raw),
        ):
            report(match.start(), '生产 TLS 禁止绕过证书验证；使用 keeva_facade 的系统证书校验传输，测试 fixture 限 #[cfg(test)]')

    skip_rule = test_skip_rule(relative)
    if skip_rule is not None:
        pattern, mask_kwargs, keywords, message = skip_rule
        if any(kw in raw for kw in keywords):
            code = rust_masked if (mask_kwargs.get('rust') and rust_masked is not None) else mask(raw, **mask_kwargs)
            for match in pattern.finditer(code):
                report(match.start(), message)

    # 6. Flutter widget test ensureSemantics() handles must dispose inside test body (try/finally),
    # because addTearDown runs after Flutter's _verifySemanticsHandlesWereDisposed assertion.
    if relative.endswith('.dart') and (
        relative.startswith(('app/test/', 'test/', 'app/test_shots/', 'test_shots/', 'app/integration_test/', 'integration_test/'))
        or '/test/' in relative
        or '/test_shots/' in relative
        or '/integration_test/' in relative
    ) and 'ensureSemantics' in raw and 'addTearDown' in raw:
        masked_dart = mask(raw)
        handles = {
            m[1]
            for m in re.finditer(
                r'\b(?:final|var|SemanticsHandle)\s+([A-Za-z_]\w*)\s*=\s*[^;\n]*\.ensureSemantics\s*\(',
                masked_dart,
            )
        }
        for handle in sorted(handles):
            pat = re.compile(
                rf'\baddTearDown\s*\(\s*(?:{re.escape(handle)}\s*\.\s*dispose\b|'
                rf'\(\s*\)\s*(?:=>|\{{[^}}]*)\s*{re.escape(handle)}\s*\.\s*dispose\s*\()'
            )
            for match in pat.finditer(masked_dart):
                report(
                    match.start(),
                    f'禁止用 addTearDown 释放 ensureSemantics() 句柄 {handle}；改用 try {{ ... }} finally {{ {handle}.dispose(); }}',
                )

    return problems


def _camel_to_snake(name):
    step = re.sub(r'([A-Z]+)([A-Z][a-z])', r'\1_\2', name)
    return re.sub(r'([a-z0-9])([A-Z])', r'\1_\2', step).lower()


def _snake_to_camel(name):
    parts = name.split('_')
    return parts[0] + ''.join(part[:1].upper() + part[1:] for part in parts[1:] if part)


def check_c_abi_parity(root=ROOT):
    """Bidirectional parity check for keeva_host.h <-> c_api.rs and KEEVA_OP_* across hosts."""
    problems = []
    hdr_path = root / 'crates/keeva_facade/include/keeva_host.h'
    capi_path = root / 'crates/keeva_facade/src/c_api.rs'
    if not hdr_path.is_file() or not capi_path.is_file():
        return problems
    hdr_raw = hdr_path.read_text(encoding='utf-8')
    hdr_code = mask(hdr_raw, cpp=True)
    capi_raw = capi_path.read_text(encoding='utf-8')
    capi_code = mask(capi_raw, rust=True, strings=False)

    # 1. KeevaPlatformVTable field parity (exact names and order).
    hv = re.search(r'\btypedef\s+struct\s+KeevaPlatformVTable\s*\{(.*?)\}\s*KeevaPlatformVTable\s*;', hdr_code, re.S)
    cv = re.search(r'\bpub\s+struct\s+KeevaPlatformVTable\s*\{(.*?)\n\}', capi_code, re.S)
    if hv and cv:
        h_fields = [a or b for a, b in re.findall(r'(?:\(\*\s*([a-zA-Z_][a-zA-Z0-9_]*)\s*\)|([a-zA-Z_][a-zA-Z0-9_]*)\s*;)', hv[1])]
        c_fields = re.findall(r'\bpub\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*:', cv[1])
        if h_fields != c_fields:
            missing_in_rust = sorted(set(h_fields) - set(c_fields))
            missing_in_hdr = sorted(set(c_fields) - set(h_fields))
            detail = (
                f'header-only={missing_in_rust}, rust-only={missing_in_hdr}'
                if (missing_in_rust or missing_in_hdr)
                else 'field order mismatch'
            )
            problems.append(
                f'crates/keeva_facade/include/keeva_host.h:1: KeevaPlatformVTable 与 c_api.rs 字段不一致（{detail}）',
            )
    else:
        problems.append(
            'crates/keeva_facade/include/keeva_host.h:1: 找不到 KeevaPlatformVTable 定义（header 或 c_api.rs）',
        )

    # 2. Exported keeva_host_* symbol parity.
    hdr_fns = set(re.findall(r'\b(keeva_host_[a-zA-Z0-9_]+)\s*\(', hdr_code))
    capi_fns = set(re.findall(r'\bextern\s+"C"\s+fn\s+(keeva_host_[a-zA-Z0-9_]+)\s*\(', capi_code))
    for fn in sorted(hdr_fns - capi_fns):
        problems.append(f'crates/keeva_facade/include/keeva_host.h:1: 声明了 {fn}，但 c_api.rs 缺少对应 extern "C" fn 导出')
    for fn in sorted(capi_fns - hdr_fns):
        problems.append(f'crates/keeva_facade/src/c_api.rs:1: 导出了 {fn}，但 keeva_host.h 缺少对应声明')

    # 3. KEEVA_OP_OK / KEEVA_OP_ERR_* parity across Rust, macOS, Windows, Linux, Android.
    hdr_ops = {k: int(v) for k, v in re.findall(r'#\s*define\s+(KEEVA_OP_(?:OK|ERR_[A-Z_]+))\s+(\d+)', hdr_raw)}
    hdr_errs = {k for k in hdr_ops if k.startswith('KEEVA_OP_ERR_')}
    if hdr_ops:
        for rust_rel, allowed_omitted in (
            ('crates/keeva_facade/src/c_api.rs', {'KEEVA_OP_ERR_UNEXPECTED'}),
            ('crates/keeva_facade/src/android_platform_jni.rs', {'KEEVA_OP_ERR_UNEXPECTED', 'KEEVA_OP_ERR_FAILED'}),
        ):
            rp = root / rust_rel
            if not rp.is_file():
                continue
            rc = mask(rp.read_text(encoding='utf-8'), rust=True)
            r_ops = {
                f'KEEVA_{k}': int(v)
                for k, v in re.findall(r'\bconst\s+(OP_(?:OK|ERR_[A-Z_]+))\s*:\s*u32\s*=\s*(\d+)', rc)
            }
            for k, v in sorted(r_ops.items()):
                if k not in hdr_ops:
                    problems.append(f'{rust_rel}:1: 未登记状态码 {k} = {v}（keeva_host.h 中不存在）')
                elif hdr_ops[k] != v:
                    problems.append(f'{rust_rel}:1: 状态码 {k} = {v} 与 keeva_host.h ({hdr_ops[k]}) 不一致')
            for k in sorted(set(hdr_ops) - set(r_ops) - allowed_omitted):
                problems.append(f'{rust_rel}:1: 缺少 keeva_host.h 状态码 {k} = {hdr_ops[k]}')

        swift_codec = root / 'app/macos/Runner/KeevaHostCodec.swift'
        if swift_codec.is_file():
            sc = mask(swift_codec.read_text(encoding='utf-8'))
            enum_m = re.search(r'\benum\s+KeevaHostOpStatus\b[^{]*\{(.*?)\}', sc, re.S)
            if enum_m:
                s_ops = {}
                for name, val in re.findall(r'\bcase\s+([a-zA-Z0-9_]+)\s*=\s*(\d+)', enum_m[1]):
                    snake = _camel_to_snake(name).upper()
                    key = 'KEEVA_OP_OK' if snake == 'OK' else f'KEEVA_OP_ERR_{snake}'
                    s_ops[key] = int(val)
                if s_ops != hdr_ops:
                    problems.append(
                        f'app/macos/Runner/KeevaHostCodec.swift:1: KeevaHostOpStatus 与 keeva_host.h 状态码不一致（swift={sorted(s_ops.items())}, header={sorted(hdr_ops.items())}）',
                    )
            else:
                problems.append('app/macos/Runner/KeevaHostCodec.swift:1: 找不到 KeevaHostOpStatus 枚举')

        kt_host = root / 'app/android/app/src/main/kotlin/tech/taicheng/keeva/AndroidPlatformHost.kt'
        if kt_host.is_file():
            kc = mask(kt_host.read_text(encoding='utf-8'))
            k_ops = {
                f'KEEVA_{k}': int(v)
                for k, v in re.findall(r'\bconst\s+val\s+(OP_(?:OK|ERR_[A-Z_]+))\s*=\s*(\d+)', kc)
            }
            if k_ops != hdr_ops:
                problems.append(
                    f'app/android/app/src/main/kotlin/tech/taicheng/keeva/AndroidPlatformHost.kt:1: OP_* 状态码与 keeva_host.h 不一致',
                )

        for cpp_rel in ('app/windows/runner/rust_host.cpp', 'app/linux/runner/rust_host.cc'):
            cp = root / cpp_rel
            if not cp.is_file():
                continue
            cc = mask(cp.read_text(encoding='utf-8'), cpp=True)
            used_errs = set(re.findall(r'\b(KEEVA_OP_ERR_[A-Z_]+)\b', cc))
            for k in sorted(hdr_errs - used_errs):
                problems.append(f'{cpp_rel}:1: 缺少 keeva_host.h 错误码映射 {k}')
            for k in sorted(used_errs - hdr_errs):
                problems.append(f'{cpp_rel}:1: 引用了 keeva_host.h 中不存在的错误码 {k}')
    return problems


def check_frb_api(root=ROOT):
    """Verify every #[frb] pub fn has >=1 Dart caller and every #[frb(sync)] is allowlisted."""
    api_dir = root / 'crates/keeva_facade/src/api'
    app_lib = root / 'app/lib'
    if not api_dir.is_dir() or not app_lib.is_dir():
        return []
    problems = []
    frb_fns = []
    for path in sorted(api_dir.rglob('*.rs')):
        rel = path.relative_to(root).as_posix()
        prod = _production_rust(path.read_text(encoding='utf-8'))
        for attr_match in _FRB_ATTR.finditer(prod):
            attr_args = attr_match[1] or ''
            is_sync = 'sync' in [tok.strip() for tok in attr_args.split(',') if tok.strip()]
            # Look forward past doc/other attributes up to the pub fn declaration.
            pos = attr_match.end()
            while pos < len(prod):
                ws = re.match(r'\s*', prod[pos:])
                pos += ws.end()
                if prod.startswith('#[', pos):
                    close = prod.find(']', pos)
                    if close < 0:
                        break
                    pos = close + 1
                    continue
                break
            fn_match = _PUB_FN.match(prod, pos)
            if fn_match is None:
                continue
            line = prod.count('\n', 0, fn_match.start()) + 1
            fn_name = fn_match[1]
            frb_fns.append((rel, line, fn_name, is_sync))

    if not frb_fns:
        return problems

    dart_chunks = []
    for dp in sorted(app_lib.rglob('*.dart')):
        drel = dp.relative_to(root).as_posix()
        if drel.startswith('app/lib/src/rust/'):
            continue
        dart_chunks.append(mask(dp.read_text(encoding='utf-8')))
    dart_idents = set(re.findall(r'[A-Za-z_][A-Za-z0-9_]*', '\n'.join(dart_chunks)))

    for rel, line, fn_name, is_sync in frb_fns:
        camel = _snake_to_camel(fn_name)
        if camel not in dart_idents:
            problems.append(
                f'{rel}:{line}: FRB 导出函数 {fn_name}（Dart: {camel}）在 app/lib/ 中无任何调用方；请移除死接口或补充调用',
            )
        if is_sync and fn_name not in FRB_SYNC_ALLOWLIST:
            problems.append(
                f'{rel}:{line}: 新增 #[frb(sync)] 端点 {fn_name} 未登记到 check_arch.py FRB_SYNC_ALLOWLIST；阻塞或 I/O 接口必须改用异步调用',
            )
    return problems


def check_orphan_rust_files(root=ROOT):
    """Fail on unreferenced .rs files under crates/*/src/ (outside lib.rs, main.rs, bin/)."""
    crates_dir = root / 'crates'
    if not crates_dir.is_dir():
        return []
    problems = []
    mod_decl = re.compile(r'(?:^|[\n;{}])\s*(?:pub(?:\([^)]*\))?\s+)?mod\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*;')
    path_attr = re.compile(r'#\s*\[\s*path\s*=\s*"([^"]+)"\s*\]')
    for crate in sorted(crates_dir.iterdir()):
        src = crate / 'src'
        if not src.is_dir():
            continue
        src_resolved = src.resolve()
        all_rs = {p.relative_to(src).as_posix(): p.read_text(encoding='utf-8') for p in sorted(src.rglob('*.rs'))}
        referenced = {'lib.rs', 'main.rs'}
        for rel, raw in all_rs.items():
            code = mask(raw, rust=True, strings=False)
            base_dir = Path(rel).parent
            stem = Path(rel).stem
            for m in mod_decl.finditer(code):
                name = m[1]
                cands = [
                    (base_dir / f'{name}.rs').as_posix().removeprefix('./'),
                    (base_dir / name / 'mod.rs').as_posix().removeprefix('./'),
                ]
                if stem not in ('lib', 'main', 'mod'):
                    cands.extend((
                        (base_dir / stem / f'{name}.rs').as_posix().removeprefix('./'),
                        (base_dir / stem / name / 'mod.rs').as_posix().removeprefix('./'),
                    ))
                for cand in cands:
                    if cand in all_rs:
                        referenced.add(cand)
            for m in path_attr.finditer(code):
                candidates = [base_dir, base_dir / 'tests']
                if stem not in ('lib', 'main', 'mod'):
                    candidates.append(base_dir / stem)
                for cand_dir in candidates:
                    resolved = (src / cand_dir / m[1]).resolve()
                    if resolved.is_relative_to(src_resolved):
                        norm = resolved.relative_to(src_resolved).as_posix()
                        if norm in all_rs:
                            referenced.add(norm)
        tests_dir = crate / 'tests'
        if tests_dir.is_dir():
            for tp in tests_dir.rglob('*.rs'):
                tcode = mask(tp.read_text(encoding='utf-8'), rust=True, strings=False)
                for m in path_attr.finditer(tcode):
                    resolved = (tp.parent / m[1]).resolve()
                    if resolved.is_relative_to(src_resolved):
                        norm = resolved.relative_to(src_resolved).as_posix()
                        if norm in all_rs:
                            referenced.add(norm)
        for rel in sorted(all_rs):
            if rel.startswith('bin/') or rel in referenced:
                continue
            problems.append(
                f'crates/{crate.name}/src/{rel}:1: 孤立的 Rust 源文件（未被任何 mod 声明或 #[path] 引用）；请删除或接入模块树',
            )
    return problems


def check_inventory(root=ROOT):
    """Exact registration check against CAPABILITIES + KeevaPlatformVTable + channel whitelists."""
    lib_path = root / 'crates/keeva_platform/src/lib.rs'
    dart_path = root / 'app/lib/platform/platform_channel.dart'
    if not lib_path.is_file():
        return ['crates/keeva_platform/src/lib.rs:1: 找不到 CAPABILITIES 清单；请在 crates/keeva_platform/src/lib.rs 声明 pub const CAPABILITIES']
    source = lib_path.read_text(encoding='utf-8')
    dart = dart_path.read_text(encoding='utf-8') if dart_path.is_file() else ''
    declaration = re.search(r'\bCAPABILITIES\s*:[^=]+?=\s*&\[(.*?)\];', source, re.S)
    if declaration is None:
        return ['crates/keeva_platform/src/lib.rs:1: 找不到 CAPABILITIES 清单；请在 crates/keeva_platform/src/lib.rs 声明 pub const CAPABILITIES']
    problems = []
    capabilities = re.findall(r'"([^"\n]+)"', declaration[1])
    header_path = root / 'crates/keeva_facade/include/keeva_host.h'
    if header_path.is_file():
        header_code = mask(header_path.read_text(encoding='utf-8'), cpp=True)
        vtable_match = re.search(
            r'\btypedef\s+struct\s+KeevaPlatformVTable\s*\{(.*?)\}\s*KeevaPlatformVTable\s*;',
            header_code,
            re.S,
        )
        if vtable_match is None:
            problems.append(
                'crates/keeva_facade/include/keeva_host.h:1: 找不到 KeevaPlatformVTable 定义；须与 CAPABILITIES 同步维护回调表',
            )
        else:
            vtable_callbacks = set(re.findall(r'\(\s*\*\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)\s*\(', vtable_match[1]))
            for capability in capabilities:
                callback = _camel_to_snake(capability)
                if callback not in vtable_callbacks:
                    cap_pos = declaration.start(1) + declaration[1].find(f'"{capability}"')
                    line = source.count('\n', 0, cap_pos) + 1
                    problems.append(
                        f'crates/keeva_platform/src/lib.rs:{line}: 能力 {capability} 缺少对应的 KeevaPlatformVTable 回调 {callback}（crates/keeva_facade/include/keeva_host.h）',
                    )
    elif capabilities:
        problems.append(
            'crates/keeva_facade/include/keeva_host.h:1: 找不到 keeva_host.h；无法校验 CAPABILITIES 与 KeevaPlatformVTable 一致性',
        )
    for match in CHANNEL_CALL.finditer(mask(dart, strings=False)):
        if match[1] not in UI_CHANNEL_METHODS:
            line = dart.count('\n', 0, match.start()) + 1
            problems.append(
                f'app/lib/platform/platform_channel.dart:{line}: 通道方法 {match[1]} 不属于 keeva/ui 白名单 UI_CHANNEL_METHODS；OS 能力必须走 Rust HostRuntime',
            )
    fill_path = root / 'app/lib/platform/android_fill_bridge.dart'
    if fill_path.is_file():
        fill_dart = fill_path.read_text(encoding='utf-8')
        for match in CHANNEL_CALL.finditer(mask(fill_dart, strings=False)):
            if match[1] not in ANDROID_FILL_METHODS:
                line = fill_dart.count('\n', 0, match.start()) + 1
                problems.append(
                    f'app/lib/platform/android_fill_bridge.dart:{line}: 系统填充通道方法 {match[1]} 未登记；请在 contract.rs 与 check_arch.py ANDROID_FILL_METHODS 同步登记',
                )
    return problems


def _strip_markdown_code(raw):
    def blank(match):
        return re.sub(r'[^\n]', ' ', match[0])

    stripped = FENCED_CODE.sub(blank, raw)
    stripped = INLINE_CODE.sub(blank, stripped)
    return HTML_COMMENT.sub(blank, stripped)


def check_markdown(relative, raw, root=ROOT):
    problems = []
    root_resolved = root.resolve()
    for match in re.finditer(r'\b(KEEPLUNE|KEELUNE)_CARGO_ARGS\b', raw):
        line = raw.count('\n', 0, match.start()) + 1
        problems.append(f'{relative}:{line}: 文档含旧拼写 {match[0]}；请统一改为 KEEVA_CARGO_ARGS')

    prose = _strip_markdown_code(raw)
    base_dir = (root_resolved / relative).parent
    for match in MD_LINK.finditer(prose):
        raw_target = match[1].strip()
        if not raw_target:
            continue
        if raw_target.startswith('<') and '>' in raw_target:
            target = raw_target[1:raw_target.index('>')].strip()
        else:
            target = raw_target.split()[0]
        if (
            not target
            or target.startswith('#')
            or target.startswith(('http://', 'https://', 'mailto:', 'file://', 'conversation://'))
            or URI_SCHEME.match(target)
        ):
            continue
        clean = urllib.parse.unquote(target.split('#', 1)[0].split('?', 1)[0]).strip()
        if not clean:
            continue
        resolved = (base_dir / clean).resolve()
        if not resolved.is_relative_to(root_resolved) or not resolved.exists():
            line = raw.count('\n', 0, match.start()) + 1
            problems.append(
                f'{relative}:{line}: Markdown 相对链接目标不存在（{target}）；请修正为仓库内真实存在的文件或目录路径',
            )
    return problems


MAX_AGENTS_MD_BYTES = 1024
ALLOWED_REPO_SKILLS = frozenset({
    '.agents/skills/verify-keeva/SKILL.md',
})


def check_agent_hygiene(root=ROOT):
    """Guard against agent-context bloat: byte budget on AGENTS.md, no SessionStart injection or unverified skills."""
    problems = []
    agents_md = root / 'AGENTS.md'
    if agents_md.is_file():
        size = len(agents_md.read_bytes())
        if size > MAX_AGENTS_MD_BYTES:
            problems.append(
                f'AGENTS.md:1: AGENTS.md 体积 {size} 字节超过上限 {MAX_AGENTS_MD_BYTES} 字节；请优先将规则下沉为类型、门禁或测试，保持根规则精简',
            )
    hooks_json = root / '.agents/hooks.json'
    if hooks_json.is_file():
        try:
            config = json.loads(hooks_json.read_text(encoding='utf-8'))
        except (OSError, ValueError):
            config = {}
        if isinstance(config, dict):
            for group_name, group in config.items():
                if isinstance(group, dict) and group.get('SessionStart'):
                    problems.append(
                        f'.agents/hooks.json:1: 禁止在 {group_name} 中配置 SessionStart 提示词注入；约束请下沉为门禁或测试',
                    )
    skills_dir = root / '.agents/skills'
    if skills_dir.is_dir():
        for skill_md in sorted(skills_dir.rglob('SKILL.md')):
            rel = skill_md.relative_to(root).as_posix()
            if rel in ALLOWED_REPO_SKILLS:
                continue
            problems.append(
                f'{rel}:1: 仓库默认禁止新增常驻 SKILL.md；高频流程优先封装为 Makefile 命令、脚本或门禁，确需技能须先过消融验证',
            )
    return problems


def doc_targets(root=ROOT):
    found = []
    for rel in ('AGENTS.md', 'CLAUDE.md', 'README.md', 'README.zh-CN.md'):
        candidate = root / rel
        if candidate.is_file():
            found.append(candidate)
    docs_dir = root / 'docs'
    if docs_dir.is_dir():
        found.extend(sorted(docs_dir.rglob('*.md')))
    skills_dir = root / '.agents/skills'
    if skills_dir.is_dir():
        found.extend(sorted(skills_dir.rglob('*.md')))
    return found


def check_docs(root=ROOT, *, md_paths=None):
    problems = []
    root_resolved = root.resolve()
    targets_to_scan = doc_targets(root_resolved) if md_paths is None else md_paths
    for path in targets_to_scan:
        resolved = path.resolve() if isinstance(path, Path) else (root_resolved / path).resolve()
        if resolved.is_relative_to(root_resolved) and resolved.is_file():
            rel = resolved.relative_to(root_resolved).as_posix()
            problems.extend(check_markdown(rel, resolved.read_text(encoding='utf-8'), root_resolved))
    if md_paths is None or any(
        (p.resolve() if isinstance(p, Path) else (root_resolved / p).resolve()).relative_to(root_resolved).as_posix()
        in {'AGENTS.md', '.agents/hooks.json'}
        or (p.resolve() if isinstance(p, Path) else (root_resolved / p).resolve()).relative_to(root_resolved).as_posix().startswith('.agents/skills/')
        for p in targets_to_scan
        if (p.resolve() if isinstance(p, Path) else (root_resolved / p).resolve()).is_relative_to(root_resolved)
    ):
        problems.extend(check_agent_hygiene(root_resolved))
    return problems


def check_sensitive_files(root=ROOT, *, rel_paths=None):
    problems = []
    candidates = list(rel_paths) if rel_paths is not None else []
    if rel_paths is None and (root / '.git').exists():
        try:
            proc = subprocess.run(
                ['git', 'ls-files', '-z'],
                cwd=root,
                capture_output=True,
                text=True,
                timeout=2,
                check=False,
            )
            if proc.returncode == 0:
                candidates = [p for p in proc.stdout.split('\0') if p]
        except (OSError, subprocess.TimeoutExpired):
            candidates = []
    for rel in sorted(set(candidates)):
        reason = is_forbidden_tracked_secret(rel)
        if reason:
            problems.append(f'{rel}:1: {reason}')
    return problems


VERSION_PARITY_CARGOS = (
    ('Cargo.toml', 'workspace.package'),
    ('tests/interop/Cargo.toml', 'package'),
    ('extensions/chrome/crypto/wasm/Cargo.toml', 'package'),
    ('extensions/chrome/test/interop/Cargo.toml', 'package'),
)
VERSION_PARITY_FILES = frozenset({
    'app/pubspec.yaml',
    'extensions/chrome/manifest.json',
    *(rel for rel, _ in VERSION_PARITY_CARGOS),
})


def _extract_toml_section_version(raw, section_header):
    code = _mask_toml_comments(raw)
    header_re = re.compile(rf'^[ \t]*\[{re.escape(section_header)}\][ \t]*$', re.M)
    next_header_re = re.compile(r'^[ \t]*\[[^\]\n]+\][ \t]*$', re.M)
    match = header_re.search(code)
    if match is None:
        return None
    body_start = match.end()
    next_match = next_header_re.search(code, pos=body_start)
    body_end = next_match.start() if next_match is not None else len(code)
    ver = re.search(r'^\s*version\s*=\s*"([^"]+)"\s*$', code[body_start:body_end], re.M)
    return ver.group(1) if ver else None


def check_version_parity(root=ROOT):
    """Verify workspace/auxiliary Cargo.toml files and Chrome manifest match app/pubspec.yaml."""
    pubspec = root / 'app/pubspec.yaml'
    if not pubspec.is_file():
        return []
    raw_pubspec = pubspec.read_text(encoding='utf-8')
    matches = re.findall(r'^version[ \t]*:[ \t]*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)[ \t]*$', raw_pubspec, re.M)
    if len(matches) != 1:
        return ['app/pubspec.yaml:1: 无法解析唯一的 version: X.Y.Z+B 版本号']
    expected = matches[0][0]
    problems = []
    for rel, section in VERSION_PARITY_CARGOS:
        target = root / rel
        if not target.is_file():
            continue
        actual = _extract_toml_section_version(target.read_text(encoding='utf-8'), section)
        if actual != expected:
            problems.append(
                f'{rel}:1: [{section}].version ({actual!r}) 与 app/pubspec.yaml ({expected!r}) 不一致；请运行 tools/bump_version.py 同步',
            )
    chrome_manifest = root / 'extensions/chrome/manifest.json'
    if chrome_manifest.is_file():
        try:
            data = json.loads(chrome_manifest.read_text(encoding='utf-8'))
            actual = data.get('version') if isinstance(data, dict) else None
        except (OSError, ValueError):
            actual = None
        if actual != expected:
            problems.append(
                f'extensions/chrome/manifest.json:1: version ({actual!r}) 与 app/pubspec.yaml ({expected!r}) 不一致；请运行 tools/bump_version.py 同步',
            )
    return problems


def check_vendor_patch(root=ROOT):
    """Ensure vendor/keepass/keeva.patch cleanly reverse-applies to vendor/keepass/."""
    vendor_dir = root / 'vendor/keepass'
    if not (vendor_dir / 'Cargo.toml').is_file():
        return []
    patch_path = vendor_dir / 'keeva.patch'
    if not patch_path.is_file():
        return ['vendor/keepass/keeva.patch:1: 缺少 vendor/keepass/keeva.patch；请基于上游 keepass 重新生成补丁']
    try:
        proc = subprocess.run(
            [
                'git',
                'apply',
                '--reverse',
                '--check',
                '--unsafe-paths',
                '--directory=vendor/keepass',
                'vendor/keepass/keeva.patch',
            ],
            cwd=root,
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        return [f'vendor/keepass/keeva.patch:1: 无法校验补丁一致性（{type(error).__name__}）；请手动运行 git apply --reverse --check']
    if proc.returncode != 0:
        detail = ' | '.join(line.strip() for line in (proc.stderr or proc.stdout).splitlines() if line.strip())[:240]
        suffix = f'（{detail}）' if detail else ''
        return [
            f'vendor/keepass/keeva.patch:1: vendor/keepass/ 源码与 keeva.patch 不同步{suffix}；修改 vendor/keepass/ 后须同步更新 keeva.patch',
        ]
    return []


def check_repository_files(root=ROOT):
    """Check filenames without reading secrets, vaults, or generated artifacts."""
    excluded = {
        '.git', '.worktrees', '.wrangler', 'target', 'build', '.dart_tool', 'node_modules', 'Pods',
        '.symlinks', 'ephemeral', '__pycache__', '.gradle', '.fenv', '.idea', '.swiftpm', 'pkg',
    }
    scripts = {'.py', '.sh', '.js', '.mjs', '.cjs', '.ts', '.rs', '.dart'}
    problems = []
    for folder, dirs, files in os.walk(root, followlinks=False):
        dirs[:] = sorted(name for name in dirs if name not in excluded)
        for name in sorted(files):
            if name == '.DS_Store':
                rel = (Path(folder) / name).relative_to(root).as_posix()
                problems.append(f'{rel}:1: 仓库禁止 .DS_Store 本机缓存；请删除该文件')
            elif name.startswith('verify_') and Path(name).suffix in scripts:
                rel = (Path(folder) / name).relative_to(root).as_posix()
                problems.append(f'{rel}:1: 禁止一次性 verify_* 探针脚本；将契约断言纳入现有门禁的回归测试')
    return problems


def code_targets(root=ROOT):
    excluded_parts = {'target', 'build', 'Pods', 'ephemeral', '.symlinks', 'node_modules', 'pkg'}
    collected = []
    rglob_specs = (
        ('app/lib', ('*.dart',)),
        ('app/test', ('*.dart',)),
        ('app/test_shots', ('*.dart',)),
        ('app/integration_test', ('*.dart',)),
        ('crates', ('*.rs',)),
        ('tests/interop', ('*.rs',)),
        ('app/macos', ('*.swift', '*.m', '*.mm')),
        ('app/android/app/src/main/kotlin', ('*.kt',)),
        ('app/android/app/src/main/java', ('*.java', '*.kt')),
        ('app/android/app/src/test', ('*.kt',)),
        ('app/windows/runner', ('*.h', '*.hpp', '*.hxx', '*.cpp', '*.cc', '*.cxx')),
        ('app/windows/native_messaging_host', ('*.h', '*.hpp', '*.hxx', '*.cpp', '*.cc', '*.cxx')),
        ('app/windows/tests', ('*.h', '*.hpp', '*.hxx', '*.cpp', '*.cc', '*.cxx')),
        ('app/linux/runner', ('*.h', '*.hpp', '*.hxx', '*.cpp', '*.cc', '*.cxx', '*.c')),
        ('app/linux/native_messaging_host', ('*.h', '*.hpp', '*.hxx', '*.cpp', '*.cc', '*.cxx', '*.c')),
        ('app/linux/tests', ('*.h', '*.hpp', '*.hxx', '*.cpp', '*.cc', '*.cxx', '*.c')),
        ('extensions/chrome', ('*.js', '*.mjs')),
        ('extensions/chrome/crypto/wasm', ('*.rs',)),
        ('extensions/chrome/test/interop', ('*.rs',)),
        ('tools/tests', ('*.py',)),
    )
    for folder, patterns in rglob_specs:
        directory = root / folder
        if directory.is_dir():
            for pattern in patterns:
                for path in directory.rglob(pattern):
                    rel = path.relative_to(root)
                    if any(part in excluded_parts for part in rel.parts):
                        continue
                    if rel.as_posix().startswith('app/lib/src/rust/'):
                        continue
                    if path.name.endswith(('.g.dart', '.freezed.dart', '.g.js', '.g.swift')):
                        continue
                    collected.append(path)
    for manifest in (
        'crates/keeva_core/Cargo.toml',
        'crates/keeva_facade/Cargo.toml',
        'crates/keeva_platform/Cargo.toml',
        'crates/keeva_native_host/Cargo.toml',
        'crates/keeva_installer/Cargo.toml',
    ):
        candidate = root / manifest
        if candidate.is_file():
            collected.append(candidate)
    return sorted(set(collected))


_CHECK_SOURCE_SUFFIXES = (
    '.dart', '.rs', '.swift', '.m', '.mm', '.kt', '.java', '.h', '.hpp', '.hxx',
    '.cpp', '.cc', '.cxx', '.c', '.js', '.mjs', '.py', 'Cargo.toml',
)


def main(argv=None, *, root=ROOT):
    root = root.resolve()
    args = sys.argv[1:] if argv is None else list(argv)
    problems = []
    if args:
        md_paths = []
        explicit_rels = []
        for arg in args:
            raw_path = Path(arg)
            path = (raw_path if raw_path.is_absolute() else root / raw_path).resolve()
            if not path.is_relative_to(root) or not path.is_file():
                problems.append(f'{path}: 找不到仓库内待检查文件；请传入仓库内真实存在的文件路径')
                continue
            rel = path.relative_to(root).as_posix()
            explicit_rels.append(rel)
            if rel.endswith('.md') or rel == '.agents/hooks.json':
                md_paths.append(path)
            if rel.endswith(_CHECK_SOURCE_SUFFIXES):
                problems.extend(check_source(rel, path.read_text(encoding='utf-8')))
        problems.extend(check_sensitive_files(root, rel_paths=explicit_rels))
        problems.extend(check_inventory(root))
        if any(
            rel in {
                'crates/keeva_facade/include/keeva_host.h',
                'crates/keeva_facade/src/c_api.rs',
                'crates/keeva_facade/src/android_platform_jni.rs',
                'app/macos/Runner/KeevaHostCodec.swift',
                'app/android/app/src/main/kotlin/tech/taicheng/keeva/AndroidPlatformHost.kt',
                'app/windows/runner/rust_host.cpp',
                'app/linux/runner/rust_host.cc',
            }
            for rel in explicit_rels
        ):
            problems.extend(check_c_abi_parity(root))
        if any(rel.startswith(('crates/keeva_facade/src/api/', 'app/lib/')) for rel in explicit_rels):
            problems.extend(check_frb_api(root))
        if any(rel.startswith('crates/') and '/src/' in rel for rel in explicit_rels):
            problems.extend(check_orphan_rust_files(root))
        if md_paths:
            problems.extend(check_docs(root, md_paths=md_paths))
        if any(rel.startswith('vendor/keepass/') for rel in explicit_rels):
            problems.extend(check_vendor_patch(root))
        if any(rel in VERSION_PARITY_FILES for rel in explicit_rels):
            problems.extend(check_version_parity(root))
    else:
        for path in code_targets(root):
            rel = path.relative_to(root).as_posix()
            problems.extend(check_source(rel, path.read_text(encoding='utf-8')))
        problems.extend(check_inventory(root))
        problems.extend(check_c_abi_parity(root))
        problems.extend(check_frb_api(root))
        problems.extend(check_orphan_rust_files(root))
        problems.extend(check_sensitive_files(root))
        problems.extend(check_docs(root))
        problems.extend(check_vendor_patch(root))
        problems.extend(check_version_parity(root))
    problems.extend(check_repository_files(root))
    if problems:
        print('\n'.join(problems))
    return int(bool(problems))


if __name__ == '__main__':
    sys.exit(main())
