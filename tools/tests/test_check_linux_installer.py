"""Isolated tests for Linux packaging and Chrome/Chromium dev host registration."""
import json
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.chrome_manifest import build_manifest
from installer.spec import load_spec
from linux.chrome_host import register, unregister
from linux.package import ELF_MACHINES, ICON_SIZES, package, render_deb_manifest_cleanup, render_deb_prerm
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

    def test_local_aur_pkgbuild_and_package_staging(self):
        repo_root = TOOLS.parent
        aur_dir = repo_root / 'packaging/aur'
        pkgbuild = aur_dir / 'PKGBUILD'
        self.assertTrue(pkgbuild.is_file())
        self.assertFalse((aur_dir / 'keeva-git').exists())

        if os.name == 'nt':
            self.assertIn("source=(\"keeva::git+file://", pkgbuild.read_text(encoding='utf-8'))
            return

        syntax = subprocess.run(['bash', '-n', str(pkgbuild)], capture_output=True, text=True)
        self.assertEqual(syntax.returncode, 0, syntax.stderr)

        head = subprocess.run(
            ['git', 'rev-parse', 'HEAD'],
            cwd=repo_root,
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        meta_script = (
            'startdir="$2"\n'
            'source "$1"\n'
            'python3 -B -c '
            '\'import json, sys; print(json.dumps({"pkgname": sys.argv[1], "source0": sys.argv[2]}))\' '
            '"$pkgname" "${source[0]}"\n'
        )
        dumped = subprocess.run(
            ['bash', '-e', '-c', meta_script, '_', str(pkgbuild), str(aur_dir)],
            capture_output=True,
            text=True,
        )
        self.assertEqual(dumped.returncode, 0, dumped.stderr)
        meta = json.loads(dumped.stdout)
        self.assertEqual(meta['pkgname'], 'keeva-git')
        self.assertTrue(meta['source0'].startswith('keeva::git+file://'), meta['source0'])
        self.assertTrue(meta['source0'].endswith(f'#commit={head}'), meta['source0'])

        spec = load_spec(repo_root)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            srcdir = root / 'src'
            fake_repo = srcdir / 'keeva'
            pkgdir = root / 'pkg'
            fake_repo.mkdir(parents=True)
            pkgdir.mkdir(parents=True)

            for name in ('tools', 'installer', 'design', 'LICENSE', 'NOTICE', 'docs', 'extensions'):
                (fake_repo / name).symlink_to(repo_root / name)
            (fake_repo / 'app').mkdir(parents=True)
            (fake_repo / 'app/assets').symlink_to(repo_root / 'app/assets')
            (fake_repo / 'app/pubspec.yaml').symlink_to(repo_root / 'app/pubspec.yaml')

            bundle_parent = root / 'bundle-work'
            bundle_parent.mkdir()
            built_bundle = self.make_bundle(bundle_parent, arch='x64')
            target_bundle = fake_repo / 'app/build/linux/x64/release/bundle'
            target_bundle.parent.mkdir(parents=True)
            built_bundle.rename(target_bundle)

            staged = subprocess.run(
                [
                    'bash', '-e', '-c',
                    'startdir="$4"; source "$1"; CARCH=x86_64; srcdir="$2"; pkgdir="$3"; package',
                    '_', str(pkgbuild), str(srcdir), str(pkgdir), str(aur_dir),
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(staged.returncode, 0, staged.stderr)

            install_rel = spec.linux.install_dir.lstrip('/')
            for rel in (spec.linux.app_bin, spec.linux.helper_bin, spec.linux.facade_so):
                path = pkgdir / install_rel / rel
                self.assertTrue(path.is_file(), f'missing {path}')
                self.assertEqual(path.stat().st_mode & 0o777, 0o755, f'unexpected mode for {path}')

            icu_path = pkgdir / install_rel / 'data/icudtl.dat'
            self.assertTrue(icu_path.is_file())
            self.assertEqual(icu_path.stat().st_mode & 0o777, 0o644)

            bin_link = pkgdir / 'usr/bin' / spec.linux.app_bin
            self.assertTrue(bin_link.is_symlink())
            self.assertEqual(os.readlink(bin_link), f'{spec.linux.install_dir}/{spec.linux.app_bin}')

            desktop_path = pkgdir / 'usr/share/applications' / spec.linux.desktop_file
            self.assertTrue(desktop_path.is_file())
            self.assertEqual(desktop_path.stat().st_mode & 0o777, 0o644)
            desktop_text = desktop_path.read_text(encoding='utf-8')
            self.assertIn(f'Exec={spec.linux.install_dir}/{spec.linux.app_bin} %u', desktop_text)
            self.assertIn('MimeType=x-scheme-handler/keeva;', desktop_text)

            for size in ICON_SIZES:
                icon_path = pkgdir / f'usr/share/icons/hicolor/{size}x{size}/apps/{spec.host_id}.png'
                self.assertTrue(icon_path.is_file(), f'missing icon {icon_path}')
                self.assertEqual(icon_path.stat().st_mode & 0o777, 0o644)

            expected_manifest = build_manifest(spec, f'{spec.linux.install_dir}/{spec.linux.helper_bin}')
            for manifest_rel in (
                spec.linux.chrome_system_manifest_path,
                spec.linux.chromium_system_manifest_path,
            ):
                manifest_path = pkgdir / manifest_rel.lstrip('/')
                self.assertTrue(manifest_path.is_file(), f'missing manifest {manifest_path}')
                self.assertEqual(manifest_path.stat().st_mode & 0o777, 0o644)
                self.assertEqual(json.loads(manifest_path.read_text(encoding='utf-8')), expected_manifest)

            for lic_name in ('LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md', 'MiSans-LICENSE.txt'):
                lic_path = pkgdir / 'usr/share/licenses/keeva-git' / lic_name
                self.assertTrue(lic_path.is_file(), f'missing license {lic_path}')
                self.assertEqual(lic_path.stat().st_mode & 0o777, 0o644)

    def test_strips_real_elf_binaries_without_mutating_input_bundle(self):
        import shutil
        if sys.platform != 'linux':
            return
        arch = {
            'x86_64': 'x64',
            'amd64': 'x64',
            'aarch64': 'arm64',
            'arm64': 'arm64',
        }.get(platform.machine().lower())
        cc = shutil.which('clang') or shutil.which('cc') or shutil.which('gcc')
        if not arch or not cc or not (shutil.which('llvm-strip') or shutil.which('strip')):
            return
        spec = load_spec()
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bundle = self.make_bundle(root, arch=arch)
            src_exe = root / 'hello.c'
            src_exe.write_text('int main(void) { return 0; }\n', encoding='utf-8')
            src_so = root / 'lib.c'
            src_so.write_text('int keeva_sym(void) { return 42; }\n', encoding='utf-8')
            subprocess.run([cc, '-g', '-o', str(bundle / spec.linux.app_bin), str(src_exe)], check=True)
            subprocess.run([cc, '-g', '-o', str(bundle / spec.linux.helper_bin), str(src_exe)], check=True)
            subprocess.run(
                [cc, '-g', '-shared', '-fPIC', '-o', str(bundle / spec.linux.facade_so), str(src_so)],
                check=True,
            )
            orig_so_size = (bundle / spec.linux.facade_so).stat().st_size
            output = root / 'out'
            deb_path, tar_path = package(bundle, output, arch, spec)
            check_packages(output, arch, spec)
            self.assertEqual((bundle / spec.linux.facade_so).stat().st_size, orig_so_size)
            self.assertTrue(deb_path.is_file() and tar_path.is_file())
            if shutil.which('dpkg-deb'):
                info = subprocess.run(['dpkg-deb', '--info', str(deb_path)], capture_output=True, text=True)
                self.assertEqual(info.returncode, 0, info.stderr)


if __name__ == '__main__':
    unittest.main()
