"""Isolated CLI tests for the native Win32/Direct2D Rust Windows single-file installer build contract."""
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.spec import load_spec
from windows.package import (
    PE_MACHINES,
    PORTABLE_DATA_DIRNAME,
    PORTABLE_MARKER_FILENAME,
    verify_matching_signatures,
)
from windows.payload import pack_payload_onto_stub, read_payload
from windows.test_package import check_package

PACKAGE = TOOLS / 'windows/package.py'
CHECKER = TOOLS / 'windows/test_package.py'


def synthetic_pe(arch: str = 'x64') -> bytes:
    pe_offset = 0x80
    buf = bytearray(0x200)
    buf[0:2] = b'MZ'
    buf[0x3C:0x40] = pe_offset.to_bytes(4, 'little')
    buf[pe_offset:pe_offset + 4] = b'PE\x00\x00'
    buf[pe_offset + 4:pe_offset + 6] = PE_MACHINES[arch].to_bytes(2, 'little')
    opt = pe_offset + 24
    buf[opt:opt + 2] = (0x020B).to_bytes(2, 'little')  # PE32+
    buf[opt + 108:opt + 112] = (16).to_bytes(4, 'little')
    return bytes(buf)


class WindowsInstallerTest(unittest.TestCase):
    def bundle(self, root, missing=None, arch='x64'):
        bundle = root / '合成 bundle'
        bundle.mkdir()
        spec = load_spec()
        pe_bytes = synthetic_pe(arch)
        for name in (spec.windows.app_exe, spec.windows.helper_exe, spec.windows.facade_dll, 'flutter_windows.dll'):
            if name != missing:
                (bundle / name).write_bytes(pe_bytes)
        if missing != 'data/':
            (bundle / 'data').mkdir()
            if missing != 'data/icudtl.dat':
                (bundle / 'data/icudtl.dat').write_bytes(b'synthetic icu')
            if missing != 'data/app.so':
                (bundle / 'data/app.so').write_bytes(b'synthetic aot')
            if missing != 'data/flutter_assets/':
                (bundle / 'data/flutter_assets').mkdir()
                (bundle / 'data/flutter_assets/synthetic.txt').write_text('synthetic asset')
        return bundle

    def crt_dir(self, root, arch='x64'):
        crt = root / 'crt'
        crt.mkdir()
        pe_bytes = synthetic_pe(arch)
        for name in load_spec().windows.crt_dlls:
            (crt / name).write_bytes(pe_bytes)
        return crt

    def run_package(self, bundle, output, arch='x64', *options, env=None):
        return subprocess.run([
            sys.executable, '-B', str(PACKAGE), '--arch', arch,
            '--bundle-dir', str(bundle), '--output-dir', str(output), *options,
        ], capture_output=True, text=True, env=env)

    def test_each_missing_core_payload_is_rejected_for_both_arches(self):
        for arch in load_spec().windows.arches:
            for missing in (
                'Keeva.exe', 'KeevaNativeMessagingHost.exe', 'keeva_facade.dll',
                'flutter_windows.dll', 'data/', 'data/icudtl.dat', 'data/app.so', 'data/flutter_assets/',
            ):
                with self.subTest(arch=arch, missing=missing), tempfile.TemporaryDirectory() as temp:
                    root = Path(temp)
                    bundle, output = self.bundle(root, missing, arch=arch), root / 'output'
                    result = self.run_package(bundle, output, arch, '--render-only')
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(missing, result.stderr)
                    self.assertFalse(output.exists())

    def test_render_only_validates_both_arches_without_stub(self):
        for arch in load_spec().windows.arches:
            with self.subTest(arch=arch), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                bundle, output = self.bundle(root, arch=arch), root / '合成 output'
                result = self.run_package(bundle, output, arch, '--render-only')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertFalse((output / 'staging/installer.html').exists())
                self.assertFalse(list(output.glob('*.exe')))
                self.assertFalse(list(output.glob('*.zip')))
                self.assertFalse((output / 'SHA256SUMS.txt').exists())
                check_package(output / 'staging', arch)
                checked = subprocess.run([
                    sys.executable, '-B', str(CHECKER), '--staging-dir', str(output / 'staging'), '--arch', arch,
                ], capture_output=True, text=True)
                self.assertEqual(checked.returncode, 0, checked.stderr)

    def test_pack_with_stub_crt_and_authenticode_trailing_bytes(self):
        spec = load_spec()
        for arch in spec.windows.arches:
            with self.subTest(arch=arch), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                bundle = self.bundle(root, arch=arch)
                crt = self.crt_dir(root, arch=arch)
                stub = root / 'keeva_installer_stub.exe'
                stub.write_bytes(synthetic_pe(arch))
                output = root / 'output'
                result = self.run_package(
                    bundle, output, arch,
                    '--stub-exe', str(stub),
                    '--crt-dir', str(crt),
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                check_package(output / 'staging', arch, output)
                artifact = output / f'{spec.app_name}-{spec.version_short}-windows-{arch}-setup.exe'
                portable = output / f'{spec.app_name}-{spec.version_short}-windows-{arch}-portable.zip'
                self.assertTrue(portable.is_file())
                manifest, files = read_payload(artifact.read_bytes())
                self.assertEqual(manifest['arch'], arch)
                self.assertNotIn(PORTABLE_MARKER_FILENAME, files)
                for dll in spec.windows.crt_dlls:
                    self.assertIn(dll, files)

                root_prefix = f'{spec.app_name}-{spec.version_short}/'
                with zipfile.ZipFile(portable, 'r') as zf:
                    zip_names = set(zf.namelist())
                    self.assertIn(f'{root_prefix}{PORTABLE_MARKER_FILENAME}', zip_names)
                    for dll in spec.windows.crt_dlls:
                        self.assertIn(f'{root_prefix}{dll}', zip_names)

                output_repeat = root / 'output-repeat'
                repeat = self.run_package(
                    bundle, output_repeat, arch,
                    '--stub-exe', str(stub),
                    '--crt-dir', str(crt),
                )
                self.assertEqual(repeat.returncode, 0, repeat.stderr)
                portable_repeat = output_repeat / f'{spec.app_name}-{spec.version_short}-windows-{arch}-portable.zip'
                self.assertEqual(portable.read_bytes(), portable_repeat.read_bytes())

                # Simulate Authenticode signature with 3 bytes alignment padding.
                signed = bytearray(artifact.read_bytes())
                signed.extend(b'\x00\x00\x00')
                cert_offset = len(signed)
                fake_cert = b'AUTHENTICODE_SIGNATURE_BYTES'
                signed.extend(fake_cert)
                sec_entry = 0x80 + 24 + 112 + 32
                struct.pack_into('<II', signed, sec_entry, cert_offset, len(fake_cert))
                s_manifest, s_files = read_payload(bytes(signed))
                self.assertEqual(s_manifest['version'], spec.version_short)
                self.assertEqual(s_files['Keeva.exe'], files['Keeva.exe'])

    def test_payload_rejects_tampering_and_traversal(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            stub = root / 'stub.exe'
            stub.write_bytes(synthetic_pe('x64'))
            out = root / 'setup.exe'
            pack_payload_onto_stub(
                stub, out,
                app_name='Keeva', app_id='tech.taicheng.keeva',
                version='1.1.2', build_number='1', arch='x64',
                bundle_files=[('Keeva.exe', b'payload')],
            )
            tampered = bytearray(out.read_bytes())
            tampered[len(stub.read_bytes()) + 3] ^= 0xFF
            with self.assertRaisesRegex(ValueError, 'SHA-256 mismatch'):
                read_payload(bytes(tampered))
            with self.assertRaisesRegex(ValueError, 'Invalid|Traversal'):
                pack_payload_onto_stub(
                    stub, out,
                    app_name='Keeva', app_id='tech.taicheng.keeva',
                    version='1.1.2', build_number='1', arch='x64',
                    bundle_files=[('../escape.exe', b'bad')],
                )

    def test_invalid_architecture_and_bundle_output_overlap_are_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            bundle = self.bundle(root)
            invalid = self.run_package(bundle, root / 'output', 'x86', '--render-only')
            self.assertNotEqual(invalid.returncode, 0)
            for output in (bundle, bundle / 'output'):
                result = self.run_package(bundle, output, 'x64', '--render-only')
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('outside the bundle', result.stderr)

    def test_missing_stub_without_render_only_fails(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            bundle, output = self.bundle(root), root / 'output'
            result = self.run_package(bundle, output, 'x64')
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('--stub-exe', result.stderr)

    def test_rejects_wrong_pe_arch_and_pdb_symbols(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            bundle, output = self.bundle(root, arch='x64'), root / 'output'
            (bundle / 'KeevaNativeMessagingHost.exe').write_bytes(synthetic_pe('arm64'))
            result = self.run_package(bundle, output, 'x64', '--render-only')
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('PE architecture mismatch', result.stderr)

            (bundle / 'KeevaNativeMessagingHost.exe').write_bytes(synthetic_pe('x64'))
            (bundle / 'Keeva.pdb').write_bytes(b'debug symbols')
            result = self.run_package(bundle, output, 'x64', '--render-only')
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('Keeva.pdb', result.stderr)

    def test_sign_command_signs_payload_and_installer_and_verifies_thumbprint_match(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            bundle, output = self.bundle(root, arch='x64'), root / 'output'
            stub = root / 'stub.exe'
            stub.write_bytes(synthetic_pe('x64'))
            log = root / 'signed.log'
            signer = root / 'fake_sign.py'
            signer.write_text(
                f'import pathlib, sys\n'
                f'target = pathlib.Path(sys.argv[1])\n'
                f'with open({str(log)!r}, "a", encoding="utf-8") as f:\n'
                f'    f.write(target.name + "\\n")\n'
                f'with open(target, "ab") as f:\n'
                f'    f.write(b"SIGNED")\n',
                encoding='utf-8',
            )
            sign_cmd = f'"{sys.executable}" "{signer}" "{{file}}"'
            result = self.run_package(
                bundle, output, 'x64',
                '--stub-exe', str(stub),
                '--sign-command', sign_cmd,
                '--skip-signature-verify',
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            signed_names = log.read_text(encoding='utf-8').splitlines()
            spec = load_spec()
            installer_name = f'{spec.app_name}-{spec.version_short}-windows-x64-setup.exe'
            portable_name = f'{spec.app_name}-{spec.version_short}-windows-x64-portable.zip'
            self.assertEqual(
                signed_names,
                [spec.windows.app_exe, spec.windows.helper_exe, spec.windows.facade_dll, installer_name],
            )
            installer_bytes = (output / installer_name).read_bytes()
            self.assertTrue(installer_bytes.endswith(b'SIGNED'))
            _, setup_files = read_payload(installer_bytes.removesuffix(b'SIGNED'))
            root_prefix = f'{spec.app_name}-{spec.version_short}/'
            with zipfile.ZipFile(output / portable_name, 'r') as zf:
                for name in (spec.windows.app_exe, spec.windows.helper_exe, spec.windows.facade_dll):
                    data = zf.read(f'{root_prefix}{name}')
                    self.assertTrue(data.endswith(b'SIGNED'), f'{name} in portable ZIP was not signed')
                    self.assertEqual(data, setup_files[name])
            self.assertEqual(
                verify_matching_signatures(
                    [bundle / spec.windows.app_exe, bundle / spec.windows.helper_exe],
                    query_fn=lambda _: 'ABCDEF0123456789',
                ),
                'ABCDEF0123456789',
            )
            with self.assertRaisesRegex(ValueError, 'Mismatched Authenticode'):
                verify_matching_signatures(
                    [bundle / spec.windows.app_exe, bundle / spec.windows.helper_exe],
                    query_fn=lambda p: 'AAA' if p.name == spec.windows.app_exe else 'BBB',
                )

    def test_stray_portable_marker_is_excluded_from_setup_and_matches_rust_constant(self):
        spec = load_spec()
        update_rs = (TOOLS.parent / 'crates/keeva_facade/src/runtime/update.rs').read_text(encoding='utf-8')
        match = re.search(
            r'pub\(crate\)\s+const\s+WINDOWS_PORTABLE_MARKER_FILENAME:\s*&str\s*=\s*"([^"]+)";',
            update_rs,
        )
        self.assertIsNotNone(match, 'Missing WINDOWS_PORTABLE_MARKER_FILENAME in update.rs')
        self.assertEqual(match.group(1), PORTABLE_MARKER_FILENAME)

        file_store_h = (TOOLS.parent / 'app/windows/runner/file_store.h').read_text(encoding='utf-8')
        marker_h_match = re.search(
            r'inline\s+constexpr\s+wchar_t\s+kPortableMarkerFilename\[\]\s*=\s*L"([^"]+)";',
            file_store_h,
        )
        self.assertIsNotNone(marker_h_match, 'Missing kPortableMarkerFilename in file_store.h')
        self.assertEqual(marker_h_match.group(1), PORTABLE_MARKER_FILENAME)
        data_dir_h_match = re.search(
            r'inline\s+constexpr\s+wchar_t\s+kPortableDataDirectoryName\[\]\s*=\s*L"([^"]+)";',
            file_store_h,
        )
        self.assertIsNotNone(data_dir_h_match, 'Missing kPortableDataDirectoryName in file_store.h')
        self.assertEqual(data_dir_h_match.group(1), PORTABLE_DATA_DIRNAME)

        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            bundle = self.bundle(root, arch='x64')
            (bundle / PORTABLE_MARKER_FILENAME).write_bytes(b'stray marker')
            stray_data = bundle / PORTABLE_DATA_DIRNAME / 'keeva' / 'settings.json'
            stray_data.parent.mkdir(parents=True, exist_ok=True)
            stray_data.write_bytes(b'{}')
            stub = root / 'stub.exe'
            stub.write_bytes(synthetic_pe('x64'))
            output = root / 'output'
            result = self.run_package(bundle, output, 'x64', '--stub-exe', str(stub))
            self.assertEqual(result.returncode, 0, result.stderr)
            check_package(output / 'staging', 'x64', output)
            setup = output / f'{spec.app_name}-{spec.version_short}-windows-x64-setup.exe'
            _, setup_files = read_payload(setup.read_bytes())
            self.assertNotIn(PORTABLE_MARKER_FILENAME, setup_files)
            self.assertFalse(
                any(k.lower().startswith(f'{PORTABLE_DATA_DIRNAME.lower()}/') for k in setup_files)
            )
            portable = output / f'{spec.app_name}-{spec.version_short}-windows-x64-portable.zip'
            with zipfile.ZipFile(portable, 'r') as zf:
                root_prefix = f'{spec.app_name}-{spec.version_short}/'
                marker_entry = f'{root_prefix}{PORTABLE_MARKER_FILENAME}'
                self.assertIn(marker_entry, zf.namelist())
                self.assertNotEqual(zf.read(marker_entry), b'stray marker')
                self.assertFalse(
                    any(
                        name.lower().startswith(
                            f'{root_prefix.lower()}{PORTABLE_DATA_DIRNAME.lower()}/'
                        )
                        for name in zf.namelist()
                    )
                )

    def test_windows_dev_chrome_host_register_and_unregister(self):
        from windows import chrome_host

        with tempfile.TemporaryDirectory() as temp:
            bundle = self.bundle(Path(temp))
            written = []
            deleted = []
            manifest = chrome_host.register(
                bundle,
                reg_writer=lambda subkey, value: written.append((subkey, value)),
            )
            self.assertTrue(manifest.is_file())
            self.assertEqual(written, [(chrome_host.CHROME_REGISTRY_SUBKEY, str(manifest))])
            chrome_host.unregister(
                bundle_dir=bundle,
                reg_deleter=lambda subkey: deleted.append(subkey),
            )
            self.assertFalse(manifest.exists())
            self.assertEqual(deleted, [chrome_host.CHROME_REGISTRY_SUBKEY])


if __name__ == '__main__':
    unittest.main()
