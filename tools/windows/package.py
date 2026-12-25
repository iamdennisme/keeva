"""Stage and pack the single-file native Win32/Direct2D Rust Windows installer (`setup.exe`)."""
import argparse
import os
from pathlib import Path
import shlex
import struct
import subprocess
import sys

TOOLS = Path(__file__).resolve().parents[1]
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

from installer.assets import generate_windows_installer_ui
from installer.checksums import write_sha256sums
from installer.chrome_manifest import write_manifest_atomic
from installer.spec import load_spec
from windows.payload import pack_payload_onto_stub

PREVIEW_HELPER = r'C:\Users\合成用户\AppData\Local\Programs\Keeva\KeevaNativeMessagingHost.exe'
PE_MACHINES = {'x64': 0x8664, 'arm64': 0xAA64}


def read_pe_machine(path: Path) -> int:
    with path.open('rb') as stream:
        dos = stream.read(64)
        if len(dos) < 64 or dos[:2] != b'MZ':
            raise ValueError(f'Invalid PE header in {path.name}')
        pe_offset = struct.unpack_from('<I', dos, 0x3C)[0]
        stream.seek(pe_offset)
        pe = stream.read(6)
        if len(pe) < 6 or pe[:4] != b'PE\x00\x00':
            raise ValueError(f'Missing PE signature in {path.name}')
        return struct.unpack_from('<H', pe, 4)[0]


def validate_bundle(bundle: Path, arch: str, spec) -> None:
    if arch not in spec.windows.arches:
        raise ValueError(f'Unsupported Windows architecture: {arch}')
    expected_machine = PE_MACHINES[arch]
    for name in (
        spec.windows.app_exe,
        spec.windows.helper_exe,
        spec.windows.facade_dll,
        'flutter_windows.dll',
    ):
        binary = bundle / name
        if not binary.is_file():
            raise ValueError(f'Missing bundle file: {name}')
        actual_machine = read_pe_machine(binary)
        if actual_machine != expected_machine:
            raise ValueError(
                f'PE architecture mismatch for {name}: expected {arch} (0x{expected_machine:04x}), got 0x{actual_machine:04x}'
            )
    if not (bundle / 'data').is_dir():
        raise ValueError('Missing bundle directory: data/')
    for rel in ('data/icudtl.dat', 'data/app.so'):
        if not (bundle / rel).is_file():
            raise ValueError(f'Missing bundle file: {rel}')
    if not (bundle / 'data/flutter_assets').is_dir():
        raise ValueError('Missing bundle directory: data/flutter_assets/')
    pdbs = sorted(p.relative_to(bundle).as_posix() for p in bundle.rglob('*.pdb'))
    if pdbs:
        raise ValueError(f'Release bundle must not contain debug symbols: {", ".join(pdbs)}')


def sign_file(path: Path, sign_command: str) -> None:
    if '{file}' not in sign_command:
        raise ValueError('Sign command template must include {file}')
    raw_tokens = shlex.split(sign_command, posix=os.name != 'nt')
    tokens = []
    for token in raw_tokens:
        if os.name == 'nt' and len(token) >= 2 and token[0] == token[-1] and token[0] in ('"', "'"):
            token = token[1:-1]
        tokens.append(str(path) if token == '{file}' else token.replace('{file}', str(path)))
    if not tokens:
        raise ValueError('Empty sign command')
    subprocess.run(tokens, check=True)


def query_authenticode_thumbprint(path: Path) -> str:
    script = (
        '$sig = Get-AuthenticodeSignature -LiteralPath $env:KEEVA_VERIFY_FILE; '
        'if ($sig.Status -ne "Valid" -or -not $sig.SignerCertificate) { exit 2 }; '
        'Write-Output $sig.SignerCertificate.Thumbprint'
    )
    result = subprocess.run(
        ['powershell', '-NoProfile', '-NonInteractive', '-Command', script],
        capture_output=True,
        text=True,
        env={**os.environ, 'KEEVA_VERIFY_FILE': str(path)},
    )
    if result.returncode != 0 or not result.stdout.strip():
        raise ValueError(f'Invalid or missing Authenticode signature: {path.name}')
    return result.stdout.strip().upper()


def verify_matching_signatures(paths: list[Path], *, query_fn=query_authenticode_thumbprint) -> str:
    thumbprints = {path.name: query_fn(path) for path in paths}
    unique = set(thumbprints.values())
    if len(unique) != 1:
        raise ValueError(f'Mismatched Authenticode signer certificates across binaries: {thumbprints}')
    return next(iter(unique))


def collect_crt_files(crt_dir: Path | None, arch: str, spec) -> list[tuple[str, bytes]]:
    if crt_dir is None:
        return []
    expected_machine = PE_MACHINES[arch]
    collected: list[tuple[str, bytes]] = []
    for name in spec.windows.crt_dlls:
        dll = crt_dir / name
        if not dll.is_file():
            raise ValueError(f'Missing App-Local CRT DLL: {dll}')
        actual = read_pe_machine(dll)
        if actual != expected_machine:
            raise ValueError(
                f'CRT PE architecture mismatch for {name}: expected {arch}, got 0x{actual:04x}'
            )
        collected.append((name, dll.read_bytes()))
    return collected


def render(bundle: Path, output: Path, arch: str, spec, *, crt_dir: Path | None = None) -> Path:
    """Render staging UI HTML, preview manifest, and optional App-Local CRT DLLs."""
    validate_bundle(bundle, arch, spec)
    if output == bundle or bundle in output.parents:
        raise ValueError('Output directory must be outside the bundle')
    staging = output / 'staging'
    staging.mkdir(parents=True, exist_ok=True)
    ui_outputs = generate_windows_installer_ui(staging, spec)
    write_manifest_atomic(staging / spec.windows.chrome_manifest_filename, spec, PREVIEW_HELPER)
    for name, data in collect_crt_files(crt_dir, arch, spec):
        (staging / name).write_bytes(data)
    return ui_outputs['installer.html']


def collect_bundle_files(bundle: Path, crt_dir: Path | None, arch: str, spec) -> list[tuple[str, bytes]]:
    files: list[tuple[str, bytes]] = []
    crt_names = set(spec.windows.crt_dlls)
    for path in sorted(bundle.rglob('*')):
        if not path.is_file():
            continue
        rel = path.relative_to(bundle).as_posix()
        if rel == spec.windows.chrome_manifest_filename:
            continue
        files.append((rel, path.read_bytes()))
    if crt_dir is not None:
        present = {rel.lower() for rel, _ in files}
        for name, data in collect_crt_files(crt_dir, arch, spec):
            if name.lower() not in present and name in crt_names:
                files.append((name, data))
    return files


def main(argv=None) -> int:
    spec = load_spec()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--arch', required=True, choices=spec.windows.arches)
    parser.add_argument('--bundle-dir', required=True, type=Path)
    parser.add_argument('--output-dir', required=True, type=Path)
    parser.add_argument('--render-only', action='store_true')
    parser.add_argument('--stub-exe', type=Path, default=None)
    parser.add_argument('--crt-dir', type=Path, default=None)
    parser.add_argument('--sign-command', default=os.environ.get('KEEVA_WINDOWS_SIGN_COMMAND') or None)
    parser.add_argument('--skip-signature-verify', action='store_true')
    args = parser.parse_args(argv)
    try:
        bundle, output = args.bundle_dir.resolve(), args.output_dir.resolve()
        crt_dir = args.crt_dir.resolve() if args.crt_dir else None
        artifact = output / f'{spec.app_name}-{spec.version_short}-windows-{args.arch}-setup.exe'
        if not args.render_only and artifact.exists():
            raise ValueError('Installer output already exists; use a fresh output directory')
        if not args.render_only and args.stub_exe is None:
            raise ValueError('Missing --stub-exe; build installer/windows/shell or pass --render-only')
        html_path = render(bundle, output, args.arch, spec, crt_dir=crt_dir)
        if not args.render_only:
            stub = args.stub_exe.resolve(strict=True)
            signed_targets = [
                bundle / spec.windows.app_exe,
                bundle / spec.windows.helper_exe,
                bundle / spec.windows.facade_dll,
            ]
            if args.sign_command:
                for target in signed_targets:
                    sign_file(target, args.sign_command)
            bundle_files = collect_bundle_files(bundle, crt_dir, args.arch, spec)
            pack_payload_onto_stub(
                stub,
                artifact,
                app_name=spec.app_name,
                app_id=spec.windows.app_id,
                version=spec.version_short,
                build_number=spec.build_number,
                arch=args.arch,
                ui_html=html_path.read_bytes(),
                bundle_files=bundle_files,
            )
            if not artifact.is_file() or artifact.stat().st_size == 0:
                raise ValueError('Packer did not produce the expected installer')
            if args.sign_command:
                sign_file(artifact, args.sign_command)
                if os.name == 'nt' and not args.skip_signature_verify:
                    verify_matching_signatures([*signed_targets, artifact])
            write_sha256sums([artifact], output / 'SHA256SUMS.txt')
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'Windows packaging failed: {error}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
