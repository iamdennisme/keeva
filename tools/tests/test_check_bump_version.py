#!/usr/bin/env python3
"""Tests for tools/bump_version.py."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT / 'tools') not in sys.path:
    sys.path.insert(0, str(ROOT / 'tools'))

import bump_version
import check_arch


def _seed_repo(root: Path, version: str = '1.1.1', build: int = 4) -> None:
    def write(rel: str, text: str) -> None:
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')

    write('app/pubspec.yaml', f'name: keeva\nversion: {version}+{build}\n')
    write(
        'Cargo.toml',
        f'[workspace]\nmembers = []\n\n[workspace.package]\nversion = "{version}"\nedition = "2024"\n',
    )
    write(
        'tests/interop/Cargo.toml',
        f'[workspace]\n\n[package]\nname = "keeva_keepassxc_interop"\nversion = "{version}"\n',
    )
    write(
        'extensions/chrome/crypto/wasm/Cargo.toml',
        f'[workspace]\n\n[package]\nname = "keeva_chrome_noise"\nversion = "{version}"\n',
    )
    write(
        'extensions/chrome/test/interop/Cargo.toml',
        f'[workspace]\n\n[package]\nname = "keeva_chrome_interop"\nversion = "{version}"\n',
    )
    write(
        'extensions/chrome/manifest.json',
        json.dumps({'manifest_version': 3, 'name': 'Keeva', 'version': version}) + '\n',
    )


class BumpVersionTest(unittest.TestCase):
    def test_bumps_all_manifests_and_satisfies_version_parity(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_repo(root, '1.1.1', 4)
            result = bump_version.bump_version('1.2.0', root=root, refresh_lockfiles=False)
            self.assertEqual(result['version'], '1.2.0')
            self.assertEqual(result['build'], '5')
            self.assertEqual(check_arch.check_version_parity(root), [])
            self.assertIn('version: 1.2.0+5', (root / 'app/pubspec.yaml').read_text(encoding='utf-8'))

    def test_explicit_build_and_keep_build_and_dry_run(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_repo(root, '1.1.1', 4)
            bump_version.bump_version('1.1.2', keep_build=True, root=root, dry_run=True, refresh_lockfiles=False)
            self.assertIn('version: 1.1.1+4', (root / 'app/pubspec.yaml').read_text(encoding='utf-8'))

            bump_version.bump_version('1.1.2', build=10, root=root, refresh_lockfiles=False)
            self.assertIn('version: 1.1.2+10', (root / 'app/pubspec.yaml').read_text(encoding='utf-8'))
            self.assertEqual(check_arch.check_version_parity(root), [])

            bump_version.bump_version('1.1.3', keep_build=True, root=root, refresh_lockfiles=False)
            self.assertIn('version: 1.1.3+10', (root / 'app/pubspec.yaml').read_text(encoding='utf-8'))

    def test_rejects_invalid_inputs(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            _seed_repo(root)
            with self.assertRaises(ValueError):
                bump_version.bump_version('1.2', root=root, refresh_lockfiles=False)
            with self.assertRaises(ValueError):
                bump_version.bump_version('1.2.0', build=5, keep_build=True, root=root, refresh_lockfiles=False)
            with self.assertRaises(ValueError):
                bump_version.bump_version('1.2.0', build=0, root=root, refresh_lockfiles=False)


if __name__ == '__main__':
    unittest.main()
