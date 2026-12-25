"""Inspect the drag-to-Applications DMG without installing it."""
from contextlib import contextmanager
import os
from pathlib import Path
import plistlib
import struct
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import chrome_host
from ds_store import parse_ds_store
from package import (
    RELEASE_APP_ENTITLEMENTS,
    RELEASE_HELPER_ENTITLEMENTS,
    assert_hardened_runtime,
    assert_release_entitlements,
    leaf_certificate_sha1,
)
from installer.checksums import verify_sha256sums
from installer.chrome_manifest import verify_manifest
from installer.spec import load_spec


@contextmanager
def mounted_disk_image(artifact: Path):
    with tempfile.TemporaryDirectory() as temp:
        mount = Path(temp).resolve() / 'mount'
        mount.mkdir()
        subprocess.run(
            ['hdiutil', 'attach', '-readonly', '-nobrowse', '-mountpoint', mount, artifact],
            check=True,
        )
        try:
            yield mount
        finally:
            subprocess.run(['hdiutil', 'detach', mount, '-force'], check=True)


def inspect_ds_store(mount: Path) -> None:
    spec = load_spec()
    entries = parse_ds_store((mount / '.DS_Store').read_bytes())
    bwsp_type, bwsp_raw = entries[('.', 'bwsp')]
    assert bwsp_type == 'blob'
    bwsp = plistlib.loads(bwsp_raw)
    assert bwsp['ShowToolbar'] is False
    assert bwsp['ShowSidebar'] is False
    assert bwsp['ShowStatusBar'] is False
    assert bwsp['WindowBounds'].endswith(
        f'{{{spec.macos.dmg_window_width}, {spec.macos.dmg_window_height}}}}}'
    ), f"Unexpected WindowBounds: {bwsp['WindowBounds']!r}"

    icvp_type, icvp_raw = entries[('.', 'icvp')]
    assert icvp_type == 'blob'
    icvp = plistlib.loads(icvp_raw)
    assert icvp['backgroundType'] == 2
    assert icvp['iconSize'] == float(spec.macos.dmg_icon_size)
    assert isinstance(icvp['backgroundImageAlias'], (bytes, bytearray)) and len(icvp['backgroundImageAlias']) > 150

    app_loc_type, app_loc_raw = entries[(f'{spec.app_name}.app', 'Iloc')]
    assert app_loc_type == 'blob'
    app_x, app_y = struct.unpack('>II', app_loc_raw[:8])
    assert (app_x, app_y) == (spec.macos.dmg_app_x, spec.macos.dmg_app_y)

    apps_loc_type, apps_loc_raw = entries[('Applications', 'Iloc')]
    assert apps_loc_type == 'blob'
    apps_x, apps_y = struct.unpack('>II', apps_loc_raw[:8])
    assert (apps_x, apps_y) == (spec.macos.dmg_apps_x, spec.macos.dmg_apps_y)


def inspect_package(artifact: Path) -> None:
    if artifact.suffix != '.dmg':
        raise AssertionError('Expected a .dmg artifact')
    spec = load_spec()
    verified = verify_sha256sums(artifact.parent / 'SHA256SUMS.txt', artifact.parent)
    assert artifact.name in verified, 'Package checksum is missing'

    with mounted_disk_image(artifact) as mount:
        visible = sorted(path.name for path in mount.iterdir() if not path.name.startswith('.'))
        assert visible == ['Applications', f'{spec.app_name}.app'], f'Unexpected DMG entries: {visible}'
        apps_link = mount / 'Applications'
        assert apps_link.is_symlink() and os.readlink(apps_link) == '/Applications'

        bg_tiff = mount / '.background/background.tiff'
        assert bg_tiff.is_file()
        header = bg_tiff.read_bytes()[:4]
        assert header in (b'II*\x00', b'MM\x00*'), 'Invalid background TIFF header'

        volume_icon = mount / '.VolumeIcon.icns'
        assert volume_icon.is_file() and volume_icon.read_bytes().startswith(b'icns'), 'Missing volume icon'
        flag = subprocess.run(
            ['/usr/bin/GetFileInfo', '-aC', mount],
            check=True, capture_output=True, text=True,
        ).stdout.strip()
        assert flag == '1', 'Missing Finder custom icon flag on volume'

        inspect_ds_store(mount)

        app = mount / f'{spec.app_name}.app'
        with (app / 'Contents/Info.plist').open('rb') as stream:
            bundle = plistlib.load(stream)
        assert bundle['CFBundleIdentifier'] == spec.host_id, 'Unexpected app identifier'
        assert os.access(app / 'Contents/MacOS' / bundle['CFBundleExecutable'], os.X_OK)
        helper_bin = app / spec.macos.helper_rel_path
        assert os.access(helper_bin, os.X_OK)
        app_leaf = leaf_certificate_sha1(app)
        assert app_leaf == leaf_certificate_sha1(helper_bin), 'App and helper certificates differ'
        for binary, identifier, expected in (
            (app, spec.host_id, RELEASE_APP_ENTITLEMENTS),
            (helper_bin, spec.host_id + '.bridge', RELEASE_HELPER_ENTITLEMENTS),
        ):
            requirement = f'=identifier "{identifier}" and certificate leaf = H"{app_leaf}"'
            subprocess.run(['codesign', '--verify', '--strict', '--deep', '-R', requirement, binary], check=True)
            assert_hardened_runtime(binary)
            assert_release_entitlements(binary, expected)

        with tempfile.TemporaryDirectory() as temp:
            check_development_registration(Path(temp).resolve(), app)


def check_development_registration(root: Path, app: Path) -> None:
    spec = load_spec()
    home = root / 'synthetic home'
    dev_manifest = home / spec.macos.user_manifest_rel_path
    chrome_host.register(home, app)
    verify_manifest(dev_manifest, spec, str(app / chrome_host.HELPER))
    for invalid_app in (
        Path('relative.app'), Path('/dir/../app'), Path('/path\nline.app'),
        Path('/tab\t.app'), Path('/control\x7f.app'),
    ):
        try:
            chrome_host.write_manifest(dev_manifest, invalid_app)
        except ValueError:
            pass
        else:
            raise AssertionError(f'Accepted invalid app path {invalid_app!r}')
    verify_manifest(dev_manifest, spec, str(app / chrome_host.HELPER))
    chrome_host.unregister(home)
    chrome_host.unregister(home)
    assert not dev_manifest.exists()


if __name__ == '__main__':
    inspect_package(Path(sys.argv[1]).resolve(strict=True))
    print('Verified DMG layout, .DS_Store, background TIFF, signed app/helper, manifest and checksums.')
