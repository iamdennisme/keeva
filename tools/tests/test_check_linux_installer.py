"""Isolated tests for Linux packaging and Chrome/Chromium dev host registration."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.spec import load_spec
from linux.chrome_host import register, unregister
from linux.package import ELF_MACHINES, package, render_deb_manifest_cleanup, render_deb_prerm
from linux.test_package import check_packages


def synthetic_elf(arch: str = 'x64') -> bytes:
    header = bytearray(64)
    header[0:4] = b'\x7fELF'
    header[4] = 2  # ELFCLASS64
    header[5] = 1  # ELFDATA2LSB
    header[18:20] = ELF_MACHINES[arch].to_bytes(2, 'little')
    return bytes(header)


class LinuxInstallerTest(unittest.TestCase):
    def make_bundle(self, root: Path, arch: str = 'x64', missing: str | None = None) -> Path:
        spec = load_spec()
        bundle = root / 'bundle'
        bundle.mkdir(parents=True)
        elf = synthetic_elf(arch)
        for rel in (
            spec.linux.app_bin,
            spec.linux.helper_bin,
            spec.linux.facade_so,
            'lib/libflutter_linux_gtk.so',
            'lib/libapp.so',
        ):
            if rel == missing:
                continue
            target = bundle / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(elf)
            if rel in (spec.linux.app_bin, spec.linux.helper_bin):
                target.chmod(0o755)
        if missing != 'data/icudtl.dat':
            (bundle / 'data').mkdir(exist_ok=True)
            (bundle / 'data/icudtl.dat').write_bytes(b'synthetic icu')
        if missing != 'data/flutter_assets/':
            assets = bundle / 'data/flutter_assets'
            assets.mkdir(parents=True, exist_ok=True)
            (assets / 'synthetic.txt').write_text('asset', encoding='utf-8')
        return bundle

    def test_packages_and_verifies_deb_and_targz_for_both_arches(self):
        spec = load_spec()
        for arch in spec.linux.arches:
            with self.subTest(arch=arch), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                bundle = self.make_bundle(root, arch=arch)
                output = root / 'out'
                deb_path, tar_path = package(bundle, output, arch, spec)
                self.assertTrue(deb_path.is_file())
                self.assertTrue(tar_path.is_file())
                check_packages(output, arch, spec)

    def test_missing_payload_and_elf_mismatch_are_rejected(self):
        spec = load_spec()
        for missing in (
            spec.linux.app_bin,
            spec.linux.helper_bin,
            spec.linux.facade_so,
            'lib/libflutter_linux_gtk.so',
            'lib/libapp.so',
            'data/icudtl.dat',
            'data/flutter_assets/',
        ):
            with self.subTest(missing=missing), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                bundle = self.make_bundle(root, arch='x64', missing=missing)
                with self.assertRaises(ValueError):
                    package(bundle, root / 'out', 'x64', spec)

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = self.make_bundle(root, arch='arm64')
            with self.assertRaisesRegex(ValueError, 'ELF architecture mismatch'):
                package(bundle, root / 'out', 'x64', spec)

    def test_debug_symbols_are_rejected(self):
        spec = load_spec()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = self.make_bundle(root, arch='x64')
            (bundle / 'lib/libapp.so.debug').write_bytes(b'debug')
            with self.assertRaisesRegex(ValueError, 'debug symbols'):
                package(bundle, root / 'out', 'x64', spec)

    def test_chrome_host_register_and_unregister(self):
        spec = load_spec()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = self.make_bundle(root, arch='x64')
            home = root / 'home'
            chrome_path, chromium_path = register(bundle, home=home)
            self.assertEqual(chrome_path, home / spec.linux.chrome_user_manifest_rel_path)
            self.assertEqual(chromium_path, home / spec.linux.chromium_user_manifest_rel_path)
            self.assertTrue(chrome_path.is_file())
            self.assertTrue(chromium_path.is_file())
            if os.name != 'nt':
                self.assertEqual(chrome_path.stat().st_mode & 0o777, 0o644)
            unregister(home=home)
            self.assertFalse(chrome_path.exists())
            self.assertFalse(chromium_path.exists())

    def test_deb_maintainer_scripts_check_running_and_cleanup_manifests(self):
        spec = load_spec()
        if os.name == 'nt':
            self.skipTest('POSIX shell required')
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            proc_root = root / 'proc'
            fake_pid = proc_root / '1234'
            fake_pid.mkdir(parents=True)
            app_abs = f'{spec.linux.install_dir}/{spec.linux.app_bin}'
            (fake_pid / 'exe').symlink_to(app_abs)

            prerm = root / 'prerm.sh'
            prerm.write_text(render_deb_prerm(spec), encoding='utf-8')
            env = {**os.environ, 'KEEVA_PROC_ROOT': str(proc_root)}
            blocked = subprocess.run(['sh', str(prerm)], env=env, capture_output=True, text=True)
            self.assertNotEqual(blocked.returncode, 0)
            self.assertIn('currently running', blocked.stderr)

            bypassed = subprocess.run(
                ['sh', str(prerm)],
                env={**env, 'KEEVA_SKIP_RUNNING_CHECK': '1'},
                capture_output=True,
                text=True,
            )
            self.assertEqual(bypassed.returncode, 0, bypassed.stderr)

            home = root / 'home'
            chrome_manifest = home / spec.linux.chrome_user_manifest_rel_path
            chromium_manifest = home / spec.linux.chromium_user_manifest_rel_path
            chrome_manifest.parent.mkdir(parents=True)
            chromium_manifest.parent.mkdir(parents=True)
            helper_abs = f'{spec.linux.install_dir}/{spec.linux.helper_bin}'
            chrome_manifest.write_text(
                json.dumps({'name': spec.host_id, 'path': helper_abs}),
                encoding='utf-8',
            )
            # Non-matching helper path must be preserved.
            chromium_manifest.write_text(
                json.dumps({'name': spec.host_id, 'path': '/custom/other/helper'}),
                encoding='utf-8',
            )
            cleanup_script = root / 'cleanup.sh'
            cleanup_script.write_text(
                '#!/bin/sh\nset -e\n' + render_deb_manifest_cleanup(spec),
                encoding='utf-8',
            )
            cleaned = subprocess.run(
                ['sh', str(cleanup_script)],
                env={**os.environ, 'KEEVA_TEST_USER_HOME': str(home)},
                capture_output=True,
                text=True,
            )
            self.assertEqual(cleaned.returncode, 0, cleaned.stderr)
            self.assertFalse(chrome_manifest.exists())
            self.assertTrue(chromium_manifest.is_file())

            # Symlinked manifest must never be followed or unlinked.
            victim = root / 'victim.json'
            victim.write_text(
                json.dumps({'name': spec.host_id, 'path': helper_abs}),
                encoding='utf-8',
            )
            chrome_manifest.symlink_to(victim)
            symlink_run = subprocess.run(
                ['sh', str(cleanup_script)],
                env={**os.environ, 'KEEVA_TEST_USER_HOME': str(home)},
                capture_output=True,
                text=True,
            )
            self.assertEqual(symlink_run.returncode, 0, symlink_run.stderr)
            self.assertTrue(victim.is_file())
            self.assertTrue(chrome_manifest.is_symlink())


if __name__ == '__main__':
    unittest.main()
