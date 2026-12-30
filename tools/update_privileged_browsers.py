#!/usr/bin/env python3
"""Sync Google Password Manager privileged Android browser allowlist (`apps.json`).

Fetches `apps.json` (or reads a local JSON file via `--input`), retains only
`"type": "android"` entries with valid release signing certificate SHA-256
fingerprints (`"build": "release"`), normalizes and sorts deterministically,
and writes the compact resource file plus source metadata.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import urllib.request

DEFAULT_URL = 'https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json'
MAX_OUTPUT_BYTES = 256 * 1024
MAX_PACKAGE_LEN = 128
PACKAGE_RE = re.compile(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$')
FINGERPRINT_RE = re.compile(r'^([0-9A-F]{2}:){31}[0-9A-F]{2}$')


def _sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def normalize_privileged_apps(raw_json: str) -> tuple[str, dict[str, int]]:
    """Filter and normalize GPM `apps.json` to release-signed Android apps only."""
    parsed = json.loads(raw_json)
    if not isinstance(parsed, dict) or not isinstance(parsed.get('apps'), list):
        raise ValueError('Expected top-level JSON object with an "apps" array')

    by_package: dict[str, list[str]] = {}
    for entry in parsed['apps']:
        if not isinstance(entry, dict) or entry.get('type') != 'android':
            continue
        info = entry.get('info')
        if not isinstance(info, dict):
            continue
        pkg = info.get('package_name')
        if not isinstance(pkg, str):
            continue
        pkg = pkg.strip()
        if not pkg or len(pkg) > MAX_PACKAGE_LEN or not PACKAGE_RE.match(pkg):
            continue
        signatures = info.get('signatures')
        if not isinstance(signatures, list):
            continue

        bucket = by_package.setdefault(pkg, [])
        for sig in signatures:
            if not isinstance(sig, dict) or sig.get('build') != 'release':
                continue
            fp = sig.get('cert_fingerprint_sha256')
            if not isinstance(fp, str):
                continue
            normalized_fp = fp.strip().upper()
            if not FINGERPRINT_RE.match(normalized_fp):
                continue
            if normalized_fp not in bucket:
                bucket.append(normalized_fp)

    apps = []
    signature_count = 0
    for pkg in sorted(by_package.keys()):
        fps = by_package[pkg]
        if not fps:
            continue
        signature_count += len(fps)
        apps.append({
            'type': 'android',
            'info': {
                'package_name': pkg,
                'signatures': [
                    {'build': 'release', 'cert_fingerprint_sha256': fp}
                    for fp in fps
                ],
            },
        })

    if not apps:
        raise ValueError('Normalized privileged Android browser list is empty')

    compact = json.dumps({'apps': apps}, ensure_ascii=False, separators=(',', ':'))
    encoded = compact.encode('utf-8')
    if len(encoded) > MAX_OUTPUT_BYTES:
        raise ValueError(f'Normalized output exceeds {MAX_OUTPUT_BYTES} bytes ({len(encoded)})')

    stats = {
        'app_count': len(apps),
        'signature_count': signature_count,
    }
    return compact, stats


def _build_metadata(
    *,
    source_url: str,
    source_bytes: bytes,
    output_path: Path,
    output_bytes: bytes,
    stats: dict[str, int],
) -> dict[str, object]:
    return {
        'source_url': source_url,
        'source_sha256': _sha256_hex(source_bytes),
        'output_file': output_path.name,
        'output_bytes': len(output_bytes),
        'output_sha256': _sha256_hex(output_bytes),
        'app_count': stats['app_count'],
        'signature_count': stats['signature_count'],
    }


def _load_source_bytes(url: str, input_path: Path | None) -> bytes:
    if input_path is not None:
        return input_path.read_bytes()
    req = urllib.request.Request(url, headers={'User-Agent': 'keeva-allowlist-sync/1'})
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read()


def verify_committed(output_path: Path, metadata_path: Path) -> None:
    """Offline check that committed output and metadata match schema and SHA-256."""
    if not output_path.is_file():
        raise ValueError(f'Missing output file: {output_path}')
    if not metadata_path.is_file():
        raise ValueError(f'Missing metadata file: {metadata_path}')

    output_bytes = output_path.read_bytes()
    if output_bytes.startswith(b'\xef\xbb\xbf'):
        raise ValueError('Output file must not contain a UTF-8 BOM')
    compact, stats = normalize_privileged_apps(output_bytes.decode('utf-8'))
    if output_bytes != compact.encode('utf-8'):
        raise ValueError(f'{output_path} is not in canonical normalized form')

    meta = json.loads(metadata_path.read_text(encoding='utf-8'))
    if not isinstance(meta, dict):
        raise ValueError('Metadata must be a JSON object')
    if meta.get('output_file') != output_path.name:
        raise ValueError(f"Metadata output_file mismatch: {meta.get('output_file')!r}")
    if meta.get('output_bytes') != len(output_bytes):
        raise ValueError(f"Metadata output_bytes mismatch: {meta.get('output_bytes')!r}")
    if meta.get('output_sha256') != _sha256_hex(output_bytes):
        raise ValueError('Metadata output_sha256 mismatch')
    if meta.get('app_count') != stats['app_count']:
        raise ValueError(f"Metadata app_count mismatch: {meta.get('app_count')!r}")
    if meta.get('signature_count') != stats['signature_count']:
        raise ValueError(f"Metadata signature_count mismatch: {meta.get('signature_count')!r}")


def main(argv: list[str] | None = None) -> int:
    repo = Path(__file__).resolve().parents[1]
    res_dir = repo / 'crates' / 'keeva_core' / 'resources'
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--url', default=DEFAULT_URL)
    parser.add_argument('--input', type=Path, default=None)
    parser.add_argument('--output', type=Path, default=res_dir / 'privileged_android_browsers.json')
    parser.add_argument('--metadata', type=Path, default=res_dir / 'PRIVILEGED_BROWSERS_SOURCE.json')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args(argv)

    if args.check and args.input is None:
        verify_committed(args.output, args.metadata)
        print(f'Verified {args.output} and {args.metadata}')
        return 0

    source_bytes = _load_source_bytes(args.url, args.input)
    compact, stats = normalize_privileged_apps(source_bytes.decode('utf-8'))
    output_bytes = compact.encode('utf-8')
    metadata = _build_metadata(
        source_url=args.url,
        source_bytes=source_bytes,
        output_path=args.output,
        output_bytes=output_bytes,
        stats=stats,
    )
    meta_bytes = (json.dumps(metadata, ensure_ascii=False, indent=2) + '\n').encode('utf-8')

    if args.check:
        if not args.output.is_file() or args.output.read_bytes() != output_bytes:
            raise ValueError(f'{args.output} differs from normalized input')
        if not args.metadata.is_file() or args.metadata.read_bytes() != meta_bytes:
            raise ValueError(f'{args.metadata} differs from expected metadata')
        print(f'Verified {args.output} against {args.input}')
        return 0

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(output_bytes)
    args.metadata.parent.mkdir(parents=True, exist_ok=True)
    args.metadata.write_bytes(meta_bytes)
    print(
        f"Wrote {args.output} ({stats['app_count']} apps, "
        f"{stats['signature_count']} release signatures, {len(output_bytes)} bytes)"
    )
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
