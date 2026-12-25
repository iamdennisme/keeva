"""Validate staged and packed Windows single-file native installer contracts."""
import argparse
from pathlib import Path
import sys

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.checksums import verify_sha256sums
from installer.chrome_manifest import verify_manifest
from installer.spec import load_spec
from windows.package import PREVIEW_HELPER
from windows.payload import read_payload


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ValueError(message)


def check_package(staging: Path, arch: str, output: Path | None = None) -> None:
    """Validate preview manifest, packed KVINST01 overlay, and checksums."""
    spec = load_spec()
    require(arch in spec.windows.arches, 'Unsupported Windows architecture')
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
    print('Verified Windows installer UI, payload, manifest and available release checksums.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
