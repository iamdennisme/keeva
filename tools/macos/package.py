"""Package a signed Keeva.app into a minimalist drag-to-Applications DMG."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from chrome_host import HELPER, HOST, SPEC
from ds_store import write_dmg_ds_store
from installer.assets import generate_macos_dmg_background
from installer.checksums import write_sha256sums


def run(*args):
    subprocess.run(args, check=True)


def app_icon_path(app: Path, info: dict[str, object]) -> Path:
    filename = info.get('CFBundleIconFile', 'AppIcon')
    if not isinstance(filename, str) or not filename or Path(filename).name != filename:
        raise SystemExit('Invalid application icon filename.')
    if not filename.endswith('.icns'):
        filename += '.icns'
    icon = app / 'Contents/Resources' / filename
    if not icon.is_file():
        raise SystemExit(f'Missing application icon: {icon}')
    return icon


def set_finder_icon(icon_path: Path, target_path: Path) -> None:
    script = '''ObjC.import('AppKit');
function run(args) {
    const image = $.NSImage.alloc.initWithContentsOfFile($(args[0]));
    if (image.isNil()) return 'missing';
    return $.NSWorkspace.sharedWorkspace.setIconForFileOptions(image, $(args[1]), 0) ? 'ok' : 'fail';
}
'''
    result = subprocess.run(
        ['/usr/bin/osascript', '-l', 'JavaScript', '-', icon_path, target_path],
        input=script, capture_output=True, text=True, check=True,
    )
    if result.stdout.strip() != 'ok':
        raise SystemExit(f'Unable to set Finder icon on {target_path.name}.')


def leaf_certificate_sha1(path: Path) -> str:
    with tempfile.TemporaryDirectory() as temp:
        prefix = Path(temp) / 'cert-'
        run('codesign', '-d', f'--extract-certificates={prefix}', path)
        leaf = Path(f'{prefix}0')
        if not leaf.is_file():
            raise SystemExit(
                f'Missing signing certificate on {path}. '
                'Set KEEVA_MACOS_SIGN_IDENTITY in .signing.env (see .signing.env.example) '
                'and rebuild with make build-macos-release before packaging.'
            )
        return hashlib.sha1(leaf.read_bytes()).hexdigest()


def assert_hardened_runtime(path: Path) -> None:
    signature = subprocess.run(
        ['codesign', '-dvv', path], check=True, capture_output=True, text=True
    )
    match = re.search(
        r'^CodeDirectory\b.*\bflags=0x([0-9a-fA-F]+)\(([^)]*)\)',
        signature.stderr,
        re.MULTILINE,
    )
    if match is None:
        raise SystemExit(f'Missing CodeDirectory flags on {path.name}.')
    flags = int(match.group(1), 16)
    names = {name.strip() for name in match.group(2).split(',') if name.strip()}
    if (flags & 0x10000) == 0 or 'runtime' not in names:
        raise SystemExit(f'Missing Hardened Runtime on {path.name}: flags=0x{flags:x}({match.group(2)})')
    if (flags & 0x2) != 0 or 'adhoc' in names:
        raise SystemExit(f'Ad-hoc signature not allowed on {path.name}: flags=0x{flags:x}({match.group(2)})')


RELEASE_APP_ENTITLEMENTS = {'com.apple.security.cs.disable-library-validation': True}
RELEASE_HELPER_ENTITLEMENTS = {}


def assert_release_entitlements(path: Path, expected: dict[str, object]) -> None:
    result = subprocess.run(
        ['codesign', '-d', '--entitlements', '-', '--xml', path],
        check=True,
        capture_output=True,
    )
    stderr_text = result.stderr.decode('utf-8', errors='replace')
    if 'warning:' in stderr_text.lower():
        raise SystemExit(
            f'codesign reported an entitlements warning on {path.name}: {stderr_text.strip()}'
        )
    entitlements = plistlib.loads(result.stdout) if result.stdout.strip() else {}
    if entitlements != expected:
        raise SystemExit(
            f'Unexpected Release entitlements on {path.name}: {entitlements!r} (expected {expected!r})'
        )


def build(app: Path, output: Path, sign_identity: str | None = None, profile: str | None = None) -> None:
    if output.suffix != '.dmg':
        raise SystemExit('Expected a .dmg output path.')
    app = app.resolve(strict=True)
    if profile and not sign_identity:
        raise SystemExit('Notarization requires DMG signing identity.')
    with (app / 'Contents/Info.plist').open('rb') as stream:
        info = plistlib.load(stream)
    if info['CFBundleIdentifier'] != HOST or not os.access(app / HELPER, os.X_OK):
        raise SystemExit('Expected the Keeva application with its executable native host.')
    helper_path = app / HELPER
    app_leaf = leaf_certificate_sha1(app)
    helper_leaf = leaf_certificate_sha1(helper_path)
    if app_leaf != helper_leaf:
        raise SystemExit(
            f'App ({app_leaf}) and helper ({helper_leaf}) must share the same signing certificate.'
        )
    for path, identifier, expected_entitlements in (
        (app, HOST, RELEASE_APP_ENTITLEMENTS),
        (helper_path, HOST + '.bridge', RELEASE_HELPER_ENTITLEMENTS),
    ):
        requirement = f'=identifier "{identifier}" and certificate leaf = H"{app_leaf}"'
        if profile:
            requirement += ' and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
        run('codesign', '--verify', '--deep', '--strict', '-R', requirement, path)
        assert_hardened_runtime(path)
        assert_release_entitlements(path, expected_entitlements)

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        stage = Path(temp)
        dmg_root = stage / 'dmg'
        dmg_root.mkdir()
        run('ditto', app, dmg_root / f'{SPEC.app_name}.app')
        os.symlink('/Applications', dmg_root / 'Applications')

        assets = generate_macos_dmg_background(stage / 'bg', SPEC)
        bg_dir = dmg_root / '.background'
        bg_dir.mkdir()
        run(
            '/usr/bin/tiffutil',
            '-cathidpicheck',
            assets['dmg-background.png'],
            assets['dmg-background@2x.png'],
            '-out',
            bg_dir / 'background.tiff',
        )

        icon = app_icon_path(app, info)
        run('ditto', icon, dmg_root / '.VolumeIcon.icns')

        rw_dmg = stage / f'{SPEC.app_name}-rw.dmg'
        run(
            'hdiutil', 'create', '-volname', SPEC.app_name, '-srcfolder', dmg_root,
            '-fs', 'HFS+', '-ov', '-format', 'UDRW', rw_dmg,
        )
        mount = stage / 'mount'
        mount.mkdir()
        run(
            'hdiutil', 'attach', '-readwrite', '-nobrowse', '-noverify',
            '-mountpoint', mount, rw_dmg,
        )
        try:
            run('/usr/bin/SetFile', '-a', 'C', mount)
            run('/usr/bin/SetFile', '-a', 'V', mount / '.background')
            write_dmg_ds_store(mount, SPEC)
        finally:
            run('hdiutil', 'detach', mount, '-force')

        dmg = stage / f'{SPEC.app_name}.dmg'
        run(
            'hdiutil', 'convert', rw_dmg, '-format', 'UDZO',
            '-imagekey', 'zlib-level=9', '-ov', '-o', dmg,
        )
        if sign_identity:
            timestamp_arg = (
                '--timestamp'
                if profile or sign_identity.startswith('Developer ID Application:')
                else '--timestamp=none'
            )
            run('codesign', '--force', '--sign', sign_identity, timestamp_arg, dmg)
        if profile:
            run('xcrun', 'notarytool', 'submit', dmg, '--keychain-profile', profile, '--wait')
            run('xcrun', 'stapler', 'staple', dmg)
            run('xcrun', 'stapler', 'validate', dmg)
        dmg.replace(output)
        set_finder_icon(icon, output)
    write_sha256sums((output,), output.parent / 'SHA256SUMS.txt')
    print(output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('app', type=Path)
    parser.add_argument('output', type=Path)
    build_args = parser.parse_args()
    os.umask(0o022)
    identity = os.getenv('DMG_SIGN_IDENTITY') or os.getenv('KEEVA_MACOS_SIGN_IDENTITY') or None
    build(build_args.app, build_args.output.resolve(), identity, os.getenv('NOTARY_PROFILE') or None)
