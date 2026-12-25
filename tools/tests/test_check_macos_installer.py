"""Exercise macOS drag-to-Applications DMG packaging, .DS_Store, and signing gates."""
from contextlib import chdir
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
sys.path.insert(0, str(TOOLS / 'macos'))

if sys.platform == 'darwin':
    import chrome_host
    import ds_store
    import package
    import test_package
    from installer.checksums import verify_sha256sums
    from installer.spec import load_spec


@unittest.skipUnless(sys.platform == 'darwin', 'macOS installer tests require macOS')
class MacOSInstallerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.binary_temporary = tempfile.TemporaryDirectory()
        cls.synthetic_binary = Path(cls.binary_temporary.name) / 'Keeva'
        try:
            subprocess.run(
                ['/usr/bin/clang', '-x', 'c', '-', '-o', cls.synthetic_binary],
                input='int main(void) { return 0; }\n',
                text=True, check=True, capture_output=True,
            )
        except BaseException:
            cls.binary_temporary.cleanup()
            raise

    @classmethod
    def tearDownClass(cls):
        cls.binary_temporary.cleanup()

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        self.spec = load_spec()
        self.app = self.root / '合成应用' / 'Keeva.app'
        contents = self.app / 'Contents'
        (contents / 'MacOS').mkdir(parents=True)
        (contents / 'Helpers').mkdir()
        (contents / 'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': self.spec.host_id,
            'CFBundleExecutable': 'Keeva',
            'CFBundleShortVersionString': self.spec.version_short,
            'CFBundleVersion': self.spec.build_number,
            'CFBundlePackageType': 'APPL',
            'CFBundleIconFile': 'AppIcon',
        }))
        (contents / 'Resources').mkdir()
        import io
        from PIL import Image
        png_buf = io.BytesIO()
        Image.new('RGBA', (16, 16), (25, 93, 221, 255)).save(png_buf, 'PNG')
        png_bytes = png_buf.getvalue()
        icon_entry = b'icp4' + struct.pack('>I', 8 + len(png_bytes)) + png_bytes
        icns_bytes = b'icns' + struct.pack('>I', 8 + len(icon_entry)) + icon_entry
        (contents / 'Resources/AppIcon.icns').write_bytes(icns_bytes)
        executable = contents / 'MacOS/Keeva'
        shutil.copy2(self.synthetic_binary, executable)
        shutil.copyfile(executable, self.app / self.spec.macos.helper_rel_path)
        (self.app / self.spec.macos.helper_rel_path).chmod(0o755)
        self.home = self.root / '合成用户'
        self.home.mkdir()
        self.manifest = self.home / self.spec.macos.user_manifest_rel_path
        self.real_run = subprocess.run

    def codesign_only(self, args, **kwargs):
        if str(args[0]) != 'codesign':
            return self.real_run(args, **kwargs)
        extraction = next((str(arg) for arg in args if str(arg).startswith('--extract-certificates=')), None)
        if extraction:
            Path(extraction.split('=', 1)[1] + '0').write_bytes(b'synthetic shared leaf certificate')
        if '-dvv' in args:
            return subprocess.CompletedProcess(args, 0, '', 'CodeDirectory v=20500 flags=0x10000(runtime)\n')
        stdout = b''
        if '--entitlements' in args:
            expected = package.RELEASE_APP_ENTITLEMENTS if Path(args[-1]).suffix == '.app' else {}
            stdout = plistlib.dumps(expected)
        return subprocess.CompletedProcess(args, 0, stdout, b'')

    def test_ds_store_round_trip_matches_spec_coordinates(self):
        fake_mount = self.root / 'fake-mount'
        (fake_mount / '.background').mkdir(parents=True)
        (fake_mount / '.background/background.tiff').write_bytes(b'II*\x00synthetic')
        ds_path = ds_store.write_dmg_ds_store(fake_mount, self.spec)
        parsed = ds_store.parse_ds_store(ds_path.read_bytes())

        bwsp = plistlib.loads(parsed[('.', 'bwsp')][1])
        self.assertFalse(bwsp['ShowToolbar'])
        self.assertFalse(bwsp['ShowSidebar'])
        self.assertFalse(bwsp['ShowStatusBar'])
        self.assertIn(f'{{{self.spec.macos.dmg_window_width}, {self.spec.macos.dmg_window_height}}}', bwsp['WindowBounds'])

        icvp = plistlib.loads(parsed[('.', 'icvp')][1])
        self.assertEqual(icvp['backgroundType'], 2)
        self.assertEqual(icvp['iconSize'], float(self.spec.macos.dmg_icon_size))
        self.assertIn(b'.background/background.tiff', icvp['backgroundImageAlias'])

        self.assertEqual(
            struct.unpack('>II', parsed[('Keeva.app', 'Iloc')][1][:8]),
            (self.spec.macos.dmg_app_x, self.spec.macos.dmg_app_y),
        )
        self.assertEqual(
            struct.unpack('>II', parsed[('Applications', 'Iloc')][1][:8]),
            (self.spec.macos.dmg_apps_x, self.spec.macos.dmg_apps_y),
        )

    def test_real_dmg_build_and_inspect_round_trip(self):
        output = self.root / '输出' / 'Keeva.dmg'
        with patch.object(package.subprocess, 'run', side_effect=self.codesign_only) as calls:
            package.build(self.app, output, None, None)
            test_package.inspect_package(output)

        commands = [call.args[0] for call in calls.call_args_list]
        self.assertFalse(any(str(cmd[0]) in ('pkgbuild', 'productbuild', 'productsign') for cmd in commands))
        self.assertTrue(any(str(cmd[0]) == '/usr/bin/tiffutil' for cmd in commands))
        self.assertEqual(verify_sha256sums(output.parent / 'SHA256SUMS.txt', output.parent), [output.name])

        output.write_bytes(output.read_bytes() + b'tampered')
        with self.assertRaisesRegex(ValueError, 'SHA-256 mismatch'):
            test_package.inspect_package(output)

    def test_development_registration_rejects_traversal_before_resolution(self):
        chrome_host.register(self.home, self.app)
        with self.assertRaises(ValueError):
            chrome_host.register(self.home, self.app / '..' / 'Keeva.app')
        with chdir(self.app.parent):
            chrome_host.register(self.home, Path('Keeva.app'))
        chrome_host.verify_manifest(self.manifest, self.spec, str(self.app / chrome_host.HELPER))
        chrome_host.unregister(self.home)
        self.assertFalse(self.manifest.exists())

    def test_signing_gates_reject_certificate_runtime_and_entitlements_drift(self):
        output = self.root / 'rejected.dmg'
        for failure, message in (
            ('certificate', 'same signing certificate'),
            ('runtime', 'Missing Hardened Runtime'),
            ('entitlements', 'Unexpected Release entitlements'),
            ('warning', 'entitlements warning'),
        ):
            def reject(args, **kwargs):
                result = self.codesign_only(args, **kwargs)
                if str(args[0]) != 'codesign':
                    return result
                extraction = next((str(arg) for arg in args if str(arg).startswith('--extract-certificates=')), None)
                if failure == 'certificate' and extraction and Path(args[-1]).suffix != '.app':
                    Path(extraction.split('=', 1)[1] + '0').write_bytes(b'different synthetic leaf')
                elif failure == 'runtime' and '-dvv' in args:
                    return subprocess.CompletedProcess(args, 0, '', 'CodeDirectory flags=0x2(adhoc)\n')
                elif failure == 'entitlements' and '--entitlements' in args:
                    return subprocess.CompletedProcess(args, 0, plistlib.dumps({'synthetic.invalid': True}), b'')
                elif failure == 'warning' and '--entitlements' in args:
                    return subprocess.CompletedProcess(args, 0, result.stdout, b'warning: synthetic warning')
                return result

            with self.subTest(failure=failure), patch.object(package.subprocess, 'run', side_effect=reject):
                with self.assertRaisesRegex(SystemExit, message):
                    package.build(self.app, output, None, None)
                self.assertFalse(output.exists())
        with self.assertRaisesRegex(SystemExit, 'Notarization requires DMG signing identity'):
            package.build(self.app, output, None, 'synthetic-profile')
        with self.assertRaisesRegex(SystemExit, 'Expected a .dmg output path'):
            package.build(self.app, self.root / 'rejected.pkg', None, None)

    def test_dmg_signing_uses_timestamp_only_for_developer_id_or_notarization(self):
        cases = (
            ('Apple Development: Synthetic', '--timestamp=none', self.root / 'dev.dmg'),
            ('Developer ID Application: Synthetic', '--timestamp', self.root / 'prod.dmg'),
        )
        for identity, expected_ts, output in cases:
            with self.subTest(identity=identity), patch.object(package.subprocess, 'run', side_effect=self.codesign_only) as calls:
                package.build(self.app, output, identity, None)
            codesign_dmg_calls = [
                call.args[0]
                for call in calls.call_args_list
                if str(call.args[0][0]) == 'codesign' and str(call.args[0][1]) == '--force'
            ]
            self.assertEqual(len(codesign_dmg_calls), 1)
            cmd = [str(part) for part in codesign_dmg_calls[0]]
            self.assertEqual(cmd[:5], ['codesign', '--force', '--sign', identity, expected_ts])
            self.assertEqual(Path(cmd[5]).suffix, '.dmg')


if __name__ == '__main__':
    unittest.main()
