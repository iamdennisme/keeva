"""Validate staged and packed Windows single-file WebView2 installer contracts."""
import argparse
from pathlib import Path
import re
import sys

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.checksums import verify_sha256sums
from installer.chrome_manifest import verify_manifest
from installer.spec import assert_no_forbidden_ui_terms, load_spec
from windows.package import PREVIEW_HELPER
from windows.payload import EMBEDDED_UI_ENTRY, read_payload


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def check_package(staging: Path, arch: str, output: Path | None = None) -> None:
    """Validate rendered UI HTML, preview manifest, packed KVINST01 overlay, and checksums."""
    spec = load_spec()
    require(arch in spec.windows.arches, 'Unsupported Windows architecture')
    html_path = staging / 'installer.html'
    require(html_path.is_file(), 'Missing rendered installer.html')
    html = html_path.read_text(encoding='utf-8')
    body_html = html.split('<script>', 1)[0]
    assert_no_forbidden_ui_terms(body_html, spec)
    require('@media (prefers-color-scheme: dark)' in html, 'Missing dark mode styles')
    require(f'data-width="{spec.windows.window_width}" data-height="{spec.windows.window_height}"' in html,
            'Window geometry differs from spec')
    require(not re.search(r'https?://', html.lower().replace('http://www.w3.org/2000/svg', '')),
            'Installer UI must not reference external URLs')
    for key in (
        'install_title', 'upgrade_title', 'install_button', 'upgrade_button',
        'done_title', 'upgrade_done_title', 'uninstall_done_title',
        'open_app_button', 'finish_button', 'uninstall_keep_vaults',
    ):
        require(spec.copy[key] in html, f'Missing installer UI copy: {key}')
    verify_manifest(staging / spec.windows.chrome_manifest_filename, spec, PREVIEW_HELPER)

    output = staging.parent if output is None else output
    artifacts = sorted(path.name for path in output.glob('*.exe'))
    sums = output / 'SHA256SUMS.txt'
    if artifacts or sums.exists():
        expected_name = f'{spec.app_name}-{spec.version_short}-windows-{arch}-setup.exe'
        require(artifacts == [expected_name], f'Unexpected release artifacts: {artifacts}')
        require(verify_sha256sums(sums, output) == artifacts, 'Release checksum coverage differs from artifacts')
        manifest, files = read_payload((output / expected_name).read_bytes())
        require(manifest['app_name'] == spec.app_name, 'Unexpected payload app_name')
        require(manifest['version'] == spec.version_short, 'Unexpected payload version')
        require(manifest['arch'] == arch, 'Unexpected payload arch')
        require(EMBEDDED_UI_ENTRY in files, 'Missing embedded UI HTML in payload')
        for rel in (
            spec.windows.app_exe,
            spec.windows.helper_exe,
            spec.windows.facade_dll,
            'flutter_windows.dll',
            'data/icudtl.dat',
            'data/app.so',
        ):
            require(rel in files, f'Missing payload entry: {rel}')
        require(spec.windows.chrome_manifest_filename not in files,
                'Prebuilt Chrome manifest must not be embedded inside payload')


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--staging-dir', required=True, type=Path)
    parser.add_argument('--output-dir', type=Path)
    parser.add_argument('--arch', required=True, choices=load_spec().windows.arches)
    args = parser.parse_args(argv)
    try:
        check_package(args.staging_dir, args.arch, args.output_dir)
    except (OSError, ValueError, KeyError) as error:
        print(f'Windows installer validation failed: {error}', file=sys.stderr)
        return 1
    print('Verified Windows WebView2 installer UI, payload, manifest and available release checksums.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
