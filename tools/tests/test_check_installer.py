"""Contract tests for the shared, build-time installer tools."""
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT / 'tools') not in sys.path:
    sys.path.insert(0, str(ROOT / 'tools'))

from installer.assets import generate_macos_dmg_background, generate_windows_installer_ui
from installer.checksums import sha256_file, verify_sha256sums, write_sha256sums
from installer.chrome_manifest import (
    build_manifest, validate_helper_path, verify_manifest, write_manifest_atomic,
)
from installer.spec import assert_no_forbidden_ui_terms, load_spec


class InstallerSpecTest(unittest.TestCase):
    def fixture(self, root):
        for name in ('installer/spec.json', 'app/pubspec.yaml', 'extensions/chrome/manifest.json'):
            target = root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes((ROOT / name).read_bytes())

    def test_repository_spec_and_immutable_fields(self):
        spec = load_spec()
        self.assertEqual(spec.app_name, 'Keeva')
        self.assertIn(f'version: {spec.version_short}+{spec.build_number}\n',
                      (ROOT / 'app/pubspec.yaml').read_text(encoding='utf-8'))
        self.assertEqual(spec.macos.install_app_path, '/Applications/Keeva.app')
        self.assertEqual((spec.macos.dmg_window_width, spec.macos.dmg_window_height), (600, 380))
        self.assertEqual(spec.windows.arches, ('x64', 'arm64'))
        self.assertFalse(spec.windows.desktop_shortcut_default)
        self.assertEqual((spec.windows.window_width, spec.windows.window_height), (380, 276))
        with self.assertRaises(TypeError):
            spec.copy['install_title'] = 'changed'

    def test_extension_key_or_origin_drift_is_rejected(self):
        for drift in ('key', 'origin', 'invalid_key'):
            with self.subTest(drift=drift), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                self.fixture(root)
                path = root / ('installer/spec.json' if drift == 'origin' else 'extensions/chrome/manifest.json')
                data = json.loads(path.read_text(encoding='utf-8'))
                if drift == 'origin':
                    data['chrome_extension_origin'] = 'chrome-extension://' + 'a' * 32 + '/'
                else:
                    data['key'] = 'c3ludGhldGlj' if drift == 'key' else '@invalid!'
                path.write_text(json.dumps(data), encoding='utf-8', newline='\n')
                with self.assertRaises(ValueError):
                    load_spec(root)

    def test_copy_and_rendered_text_reject_all_forbidden_terms(self):
        spec = load_spec()
        for term in spec.forbidden_ui_terms:
            with self.subTest(term=term), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                self.fixture(root)
                path = root / 'installer/spec.json'
                data = json.loads(path.read_text(encoding='utf-8'))
                data['copy']['install_title'] += term.upper()
                path.write_text(json.dumps(data), encoding='utf-8', newline='\n')
                with self.assertRaises(ValueError):
                    load_spec(root)
                with self.assertRaises(ValueError):
                    assert_no_forbidden_ui_terms('<h1>' + term.upper() + '</h1>', spec)

    def test_version_requires_one_complete_numeric_version_and_build(self):
        invalid = ('', 'version: 1.0.0\n', 'version: 1.0.0+abc\n',
                   'version: 1.0+1\n', 'version: 1.0.0+1 trailing\n',
                   'version\n: 1.0.0+1\n',
                   'version: 1.0.0+1\nversion: 2.0.0+2\n')
        for content in invalid:
            with self.subTest(content=content), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                self.fixture(root)
                (root / 'app/pubspec.yaml').write_text(content)
                with self.assertRaises(ValueError):
                    load_spec(root)
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self.fixture(root)
            (root / 'app/pubspec.yaml').write_text('version: 12.34.56+78\n')
            spec = load_spec(root)
            self.assertEqual((spec.version_short, spec.build_number), ('12.34.56', '78'))


class ChromeManifestTest(unittest.TestCase):
    def test_absolute_paths_round_trip_for_both_platforms(self):
        spec = load_spec()
        for helper in ('/Applications/Keeva.app/Contents/Helpers/KeevaNativeMessagingHost',
                       r'C:\Users\合成用户\Programs\Keeva\KeevaNativeMessagingHost.exe'):
            with self.subTest(helper=helper), tempfile.TemporaryDirectory() as temp:
                self.assertEqual(validate_helper_path(helper), helper)
                self.assertEqual(build_manifest(spec, helper), {
                    'name': spec.host_id, 'description': spec.app_name, 'path': helper,
                    'type': 'stdio', 'allowed_origins': [spec.chrome_extension_origin],
                })
                destination = Path(temp) / 'nested/manifest.json'
                write_manifest_atomic(destination, spec, helper)
                verify_manifest(destination, spec, helper)
                if os.name != 'nt':
                    self.assertEqual(destination.stat().st_mode & 0o777, 0o644)
                self.assertEqual(list(destination.parent.iterdir()), [destination])
                with self.assertRaises(ValueError):
                    verify_manifest(destination, spec, helper + '.wrong')
                data = json.loads(destination.read_text(encoding='utf-8'))
                data['extra'] = True
                destination.write_text(json.dumps(data), encoding='utf-8', newline='\n')
                with self.assertRaises(ValueError):
                    verify_manifest(destination, spec, helper)
                destination.write_text(
                    json.dumps(build_manifest(spec, helper))[:-1] + ', "type":"stdio"}',
                    encoding='utf-8', newline='\n',
                )
                with self.assertRaises(ValueError):
                    verify_manifest(destination, spec, helper)

    def test_unsafe_paths_are_rejected_before_writing(self):
        invalid = ('helper', '../helper', r'C:helper.exe', r'\Keeva\helper.exe',
                   '//server/share/KeevaNativeMessagingHost.exe',
                   '/Applications/../helper', r'C:\Keeva\..\helper.exe',
                   '/helper\n', '/helper\t', '/helper\x00', '/helper\x7f', '/helper\x85')
        for helper in invalid:
            with self.subTest(helper=repr(helper)), tempfile.TemporaryDirectory() as temp:
                with self.assertRaises(ValueError):
                    validate_helper_path(helper)
                destination = Path(temp) / 'manifest.json'
                with self.assertRaises(ValueError):
                    write_manifest_atomic(destination, load_spec(), helper)
                self.assertEqual(list(Path(temp).iterdir()), [])

    def test_failed_atomic_replace_preserves_destination_and_cleans_temp(self):
        with tempfile.TemporaryDirectory() as temp:
            destination = Path(temp) / 'manifest.json'
            destination.write_text('previous')
            with patch('installer.chrome_manifest.os.replace', side_effect=OSError('synthetic failure')):
                with self.assertRaises(OSError):
                    write_manifest_atomic(destination, load_spec(), '/synthetic/helper')
            self.assertEqual(destination.read_text(), 'previous')
            self.assertEqual(list(Path(temp).iterdir()), [destination])


class InstallerAssetsTest(unittest.TestCase):
    def test_all_assets_match_platform_formats_and_copy(self):
        spec = load_spec()
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            mac = generate_macos_dmg_background(root / 'macos', spec)
            self.assertEqual(set(mac), {'dmg-background.png', 'dmg-background@2x.png'})
            for name, expected_size in (
                ('dmg-background.png', (600, 352)),
                ('dmg-background@2x.png', (1200, 704)),
            ):
                with Image.open(mac[name]) as image:
                    self.assertEqual(image.size, expected_size)
                    self.assertEqual(image.format, 'PNG')
                    self.assertEqual(image.mode, 'RGB')

            win = generate_windows_installer_ui(root / 'windows', spec)
            self.assertEqual(set(win), {'installer.html'})
            html = win['installer.html'].read_text(encoding='utf-8')
            body_html = html.split('<script>', 1)[0]
            assert_no_forbidden_ui_terms(body_html, spec)
            self.assertIn('@media (prefers-color-scheme: dark)', html)
            self.assertIn('data-width="380" data-height="276"', html)
            self.assertIn(f'v{spec.version_short}', html)
            self.assertIn(spec.copy['install_button'], html)
            self.assertIn(spec.copy['open_app_button'], html)
            self.assertIn(spec.copy['uninstall_keep_vaults'], html)
            self.assertNotRegex(
                html.lower().replace('http://www.w3.org/2000/svg', ''),
                r'https?://',
            )
            tokens = json.loads((ROOT / 'design/tokens.json').read_text(encoding='utf-8'))
            for theme in ('light', 'dark'):
                for role in ('surface', 'container', 'outline', 'on-surface', 'on-surface-variant', 'teal-c', 'on-teal-c'):
                    self.assertIn(tokens['colors'][theme][role], html)
            # Ensure SVG defs clipPath is present and every HTML/SVG id is unique.
            self.assertIn('km0-keeva-mark-clip', html)
            self.assertIn('km5-keeva-mark-clip', html)
            ids = re.findall(r'\bid="([^"]+)"', html)
            self.assertEqual(len(ids), len(set(ids)), f'Duplicate ids found: {ids}')
            self.assertIn('window.chrome.webview.postMessage', html)
            self.assertTrue(re.search(r'\.hidden\s*\{\s*display:\s*none\s*!important;\s*\}', html))


class InstallerChecksumsTest(unittest.TestCase):
    def test_sorted_checksums_round_trip_and_detect_tampering_or_missing_file(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            first, second = root / 'a.dmg', root / 'b.exe'
            first.write_bytes(b'synthetic macOS package')
            second.write_bytes(b'synthetic Windows package')
            sums = root / 'SHA256SUMS.txt'
            self.assertEqual(write_sha256sums(iter((second, first)), sums), sums)
            self.assertEqual(
                sums.read_bytes(),
                f'{sha256_file(first)}  a.dmg\n{sha256_file(second)}  b.exe\n'.encode('utf-8'),
            )
            self.assertEqual(verify_sha256sums(sums, root), ['a.dmg', 'b.exe'])
            first.write_bytes(b'tampered')
            with self.assertRaises(ValueError):
                verify_sha256sums(sums, root)
            write_sha256sums((first, second), sums)
            second.unlink()
            with self.assertRaises(ValueError):
                verify_sha256sums(sums, root)

    def test_writer_rejects_duplicate_names_nonfiles_and_empty_input(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            nested = root / 'nested'
            nested.mkdir()
            first, duplicate = root / 'same.dmg', nested / 'same.dmg'
            first.write_bytes(b'a')
            duplicate.write_bytes(b'b')
            for paths in ((first, duplicate), (nested,), (root / 'missing',), ()):
                with self.subTest(paths=paths), self.assertRaises(ValueError):
                    write_sha256sums(paths, root / 'SHA256SUMS.txt')

    def test_parser_rejects_traversal_empty_malformed_and_duplicate_entries(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            artifact = root / 'safe.dmg'
            artifact.write_bytes(b'synthetic')
            digest = sha256_file(artifact)
            invalid = ('', '\n', f'{digest}  ../safe.dmg\n', f'{digest}  sub/safe.dmg\n',
                       f'{digest}  sub\\safe.dmg\n', f'{digest}  ..\n',
                       f'{digest} safe.dmg\n', f'{digest.upper()}  safe.dmg\n',
                       f'{digest}  safe.dmg\r\n', f'{digest}  safe.dmg',
                       f'{digest}  safe.dmg\n{digest}  safe.dmg\n', 'invalid  safe.dmg\n')
            sums = root / 'SHA256SUMS.txt'
            for content in invalid:
                with self.subTest(content=content):
                    sums.write_text(content, encoding='utf-8', newline='\n')
                    with self.assertRaises(ValueError):
                        verify_sha256sums(sums, root)

    def test_checksum_entry_cannot_escape_through_symlink(self):
        with tempfile.TemporaryDirectory() as temp, tempfile.TemporaryDirectory() as external:
            root = Path(temp)
            target = Path(external) / 'external.dmg'
            target.write_bytes(b'synthetic')
            linked = root / 'linked.dmg'
            sums = root / 'SHA256SUMS.txt'
            sums.write_text(f'{sha256_file(target)}  linked.dmg\n', encoding='utf-8', newline='\n')
            try:
                linked.symlink_to(target)
            except OSError as exc:
                if os.name != 'nt' or getattr(exc, 'winerror', None) != 1314:
                    raise
                linked.write_bytes(b'synthetic')
                real_resolve = Path.resolve
                expected_linked = real_resolve(linked)
                expected_target = real_resolve(target)

                def fake_resolve(path_self, strict=False):
                    resolved = real_resolve(path_self, strict=strict)
                    return expected_target if resolved == expected_linked else resolved

                with patch.object(Path, 'resolve', fake_resolve):
                    with self.assertRaises(ValueError):
                        verify_sha256sums(sums, root)
                return
            with self.assertRaises(ValueError):
                verify_sha256sums(sums, root)


if __name__ == '__main__':
    unittest.main()
