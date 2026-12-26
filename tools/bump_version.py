#!/usr/bin/env python3
"""Bump Keeva version across app/pubspec.yaml, Cargo manifests, and Chrome manifest."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
SEMVER_RE = re.compile(r'^[0-9]+\.[0-9]+\.[0-9]+$')
PUBSPEC_VERSION_RE = re.compile(r'^version[ \t]*:[ \t]*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)[ \t]*$', re.M)
CARGO_VERSION_RE = re.compile(r'^(\s*version\s*=\s*")([0-9]+\.[0-9]+\.[0-9]+)("\s*)$', re.M)

WORKSPACE_CARGO = 'Cargo.toml'
AUX_CARGOS = (
    'tests/interop/Cargo.toml',
    'extensions/chrome/crypto/wasm/Cargo.toml',
    'extensions/chrome/test/interop/Cargo.toml',
)
CHROME_MANIFEST = 'extensions/chrome/manifest.json'
PUBSPEC_PATH = 'app/pubspec.yaml'


def parse_pubspec_version(text: str) -> tuple[str, int]:
    matches = list(PUBSPEC_VERSION_RE.finditer(text))
    if len(matches) != 1:
        raise ValueError(f'expected exactly one version: X.Y.Z+B line in {PUBSPEC_PATH}')
    return matches[0].group(1), int(matches[0].group(2))


def replace_section_version(text: str, section_header: str, new_version: str) -> str:
    header_re = re.compile(rf'^[ \t]*\[{re.escape(section_header)}\][ \t]*(?:#.*)?$', re.M)
    next_header_re = re.compile(r'^[ \t]*\[[^\]\n]+\][ \t]*(?:#.*)?$', re.M)
    match = header_re.search(text)
    if match is None:
        raise ValueError(f'missing [{section_header}] section')
    body_start = match.end()
    next_match = next_header_re.search(text, pos=body_start)
    body_end = next_match.start() if next_match is not None else len(text)
    block = text[body_start:body_end]
    replaced, count = CARGO_VERSION_RE.subn(rf'\g<1>{new_version}\g<3>', block, count=1)
    if count != 1:
        raise ValueError(f'missing version = "X.Y.Z" inside [{section_header}]')
    return text[:body_start] + replaced + text[body_end:]


def bump_version(
    version: str,
    *,
    build: int | None = None,
    keep_build: bool = False,
    root: Path = ROOT,
    dry_run: bool = False,
    refresh_lockfiles: bool = True,
) -> dict[str, str]:
    if not SEMVER_RE.fullmatch(version):
        raise ValueError(f'invalid version {version!r}; expected X.Y.Z')
    if build is not None and keep_build:
        raise ValueError('cannot specify both --build and --keep-build')
    if build is not None and build <= 0:
        raise ValueError('--build must be a positive integer')

    root = root.resolve()
    pubspec_file = root / PUBSPEC_PATH
    pubspec_raw = pubspec_file.read_text(encoding='utf-8')
    _, current_build = parse_pubspec_version(pubspec_raw)
    next_build = current_build if keep_build else (build if build is not None else current_build + 1)

    updated: dict[str, str] = {}

    updated[PUBSPEC_PATH] = PUBSPEC_VERSION_RE.sub(
        f'version: {version}+{next_build}',
        pubspec_raw,
        count=1,
    )

    ws_cargo_file = root / WORKSPACE_CARGO
    updated[WORKSPACE_CARGO] = replace_section_version(
        ws_cargo_file.read_text(encoding='utf-8'),
        'workspace.package',
        version,
    )

    for rel in AUX_CARGOS:
        cargo_file = root / rel
        updated[rel] = replace_section_version(
            cargo_file.read_text(encoding='utf-8'),
            'package',
            version,
        )

    chrome_file = root / CHROME_MANIFEST
    chrome_data = json.loads(chrome_file.read_text(encoding='utf-8'))
    chrome_data['version'] = version
    # Preserve compact formatting used in extensions/chrome/manifest.json.
    chrome_raw = chrome_file.read_text(encoding='utf-8')
    new_chrome, count = re.subn(
        r'("version"\s*:\s*")[^"]*(")',
        rf'\g<1>{version}\g<2>',
        chrome_raw,
        count=1,
    )
    if count != 1:
        raise ValueError(f'could not update version field in {CHROME_MANIFEST}')
    json.loads(new_chrome)
    updated[CHROME_MANIFEST] = new_chrome

    if not dry_run:
        for rel, content in updated.items():
            (root / rel).write_text(content, encoding='utf-8')
        if refresh_lockfiles:
            lock_targets = (
                WORKSPACE_CARGO,
                *AUX_CARGOS,
            )
            for rel in lock_targets:
                subprocess.run(
                    ['cargo', 'update', '--workspace', '--offline', '--manifest-path', str(root / rel)],
                    cwd=root,
                    check=True,
                )

    return {
        'version': version,
        'build': str(next_build),
        'files': ', '.join(updated.keys()),
    }


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('version', help='New semantic version (X.Y.Z)')
    parser.add_argument('--build', type=int, default=None, help='Explicit build number')
    parser.add_argument('--keep-build', action='store_true', help='Keep existing build number')
    parser.add_argument('--no-lockfile', action='store_true', help='Skip cargo lockfile refresh')
    parser.add_argument('--dry-run', action='store_true', help='Validate without writing files')
    args = parser.parse_args(argv)
    result = bump_version(
        args.version,
        build=args.build,
        keep_build=args.keep_build,
        dry_run=args.dry_run,
        refresh_lockfiles=not args.no_lockfile,
    )
    mode = 'dry-run' if args.dry_run else 'updated'
    print(f'{mode}: {result["version"]}+{result["build"]} ({result["files"]})')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
