"""Validate staged and packed Windows installer and portable ZIP contracts."""
import argparse
from pathlib import Path
import sys
import zipfile

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.checksums import verify_sha256sums
from installer.chrome_manifest import verify_manifest
from installer.spec import load_spec
from windows.package import PORTABLE_DATA_DIRNAME, PORTABLE_MARKER_FILENAME, PREVIEW_HELPER
from windows.payload import read_payload


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def check_package(staging: Path, arch: str, output: Path | None = None) -> None:
    """Validate preview manifest, packed KVINST02 overlay, portable ZIP, and checksums."""
    spec = load_spec()
    require(arch in spec.windows.arches, 'Unsupported Windows architecture')
    verify_manifest(staging / spec.windows.chrome_manifest_filename, spec, PREVIEW_HELPER)

    output = staging.parent if output is None else output
    artifacts = sorted(path.name for path in [*output.glob('*.exe'), *output.glob('*.zip')])
    sums = output / 'SHA256SUMS.txt'
    if artifacts or sums.exists():
        expected_setup = f'{spec.app_name}-{spec.version_short}-windows-{arch}-setup.exe'
        expected_portable = f'{spec.app_name}-{spec.version_short}-windows-{arch}-portable.zip'
        expected_names = sorted([expected_setup, expected_portable])
        require(artifacts == expected_names, f'Unexpected release artifacts: {artifacts}')
        require(verify_sha256sums(sums, output) == expected_names, 'Release checksum coverage differs from artifacts')
        manifest, files = read_payload((output / expected_setup).read_bytes())
        require(manifest['app_name'] == spec.app_name, 'Unexpected payload app_name')
        require(manifest['version'] == spec.version_short, 'Unexpected payload version')
        require(manifest['arch'] == arch, 'Unexpected payload arch')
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
        portable_data_prefix = f'{PORTABLE_DATA_DIRNAME.lower()}/'
        require(PORTABLE_MARKER_FILENAME not in files,
                'Portable marker must not be embedded inside setup.exe')
        require(
            not any(
                rel.lower() == PORTABLE_DATA_DIRNAME.lower()
                or rel.lower().startswith(portable_data_prefix)
                for rel in files
            ),
            'Portable user-data must not be embedded inside setup.exe',
        )

        root_prefix = f'{spec.app_name}-{spec.version_short}/'
        zip_files: dict[str, bytes] = {}
        with zipfile.ZipFile(output / expected_portable, 'r') as zf:
            require(zf.testzip() is None, 'Corrupt entry in portable ZIP')
            names = zf.namelist()
            require(len(names) == len(set(names)), 'Duplicate entries in portable ZIP')
            for entry in names:
                require(entry.startswith(root_prefix), f'Unexpected portable ZIP root entry: {entry}')
                require('\\' not in entry and '..' not in entry.split('/'),
                        f'Unsafe path in portable ZIP: {entry}')
                rel = entry[len(root_prefix):]
                require(bool(rel), 'Empty relative path in portable ZIP')
                zip_files[rel] = zf.read(entry)

        for rel in (
            spec.windows.app_exe,
            spec.windows.helper_exe,
            spec.windows.facade_dll,
            'flutter_windows.dll',
            'data/icudtl.dat',
            'data/app.so',
            PORTABLE_MARKER_FILENAME,
        ):
            require(rel in zip_files, f'Missing portable ZIP entry: {rel}')
        require(
            any(rel.startswith('data/flutter_assets/') for rel in zip_files),
            'Missing data/flutter_assets/ entries in portable ZIP',
        )
        require(
            spec.windows.chrome_manifest_filename not in zip_files,
            'Prebuilt Chrome manifest must not be embedded inside portable ZIP',
        )
        require(
            'KeevaUninstall.exe' not in zip_files,
            'Uninstaller must not be embedded inside portable ZIP',
        )
        require(
            not any(rel.lower().endswith('.pdb') for rel in zip_files),
            'Debug symbols must not be embedded inside portable ZIP',
        )
        require(
            not any(
                rel.lower() == PORTABLE_DATA_DIRNAME.lower()
                or rel.lower().startswith(portable_data_prefix)
                for rel in zip_files
            ),
            'Portable user-data must not be embedded inside portable ZIP',
        )
        for dll in spec.windows.crt_dlls:
            if (staging / dll).is_file():
                require(dll in files, f'Missing CRT DLL in setup.exe payload: {dll}')
                require(dll in zip_files, f'Missing CRT DLL in portable ZIP: {dll}')
        zip_without_marker = {k: v for k, v in zip_files.items() if k != PORTABLE_MARKER_FILENAME}
        require(zip_without_marker == files, 'Portable ZIP contents differ from setup.exe payload')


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
    print('Verified Windows installer UI, payload, manifest and available release checksums.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
