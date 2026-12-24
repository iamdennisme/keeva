#!/usr/bin/env python3
"""Cross-platform build script for the Chrome extension Noise WASM binary."""
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys


def _split_windows_args(raw: str) -> list[str]:
    tokens: list[str] = []
    current: list[str] = []
    quote: str | None = None
    has_token = False
    for ch in raw:
        if quote is not None:
            if ch == quote:
                quote = None
            else:
                current.append(ch)
        elif ch in ('"', "'"):
            quote = ch
            has_token = True
        elif ch.isspace():
            if has_token or current:
                tokens.append(''.join(current))
                current = []
                has_token = False
        else:
            current.append(ch)
            has_token = True
    if quote is not None:
        raise ValueError('No closing quotation')
    if has_token or current:
        tokens.append(''.join(current))
    return tokens


def parse_cargo_args(raw: str, *, is_windows: bool | None = None) -> list[str]:
    if not raw:
        return []
    windows = os.name == 'nt' if is_windows is None else is_windows
    if not windows:
        return shlex.split(raw, posix=True)
    return _split_windows_args(raw)


def _resolve_config_value(value: str, base_dir: Path) -> str:
    if not value:
        return value
    candidate = Path(value)
    if candidate.is_absolute():
        return value
    if '=' in value and not (base_dir / value).exists() and not candidate.exists():
        return value
    return str((base_dir / candidate).resolve())


def resolve_cargo_config_args(args: list[str], base_dir: Path) -> list[str]:
    resolved: list[str] = []
    i = 0
    while i < len(args):
        arg = args[i]
        if arg == '--config' and i + 1 < len(args):
            resolved.append(arg)
            resolved.append(_resolve_config_value(args[i + 1], base_dir))
            i += 2
            continue
        if arg.startswith('--config='):
            value = arg[len('--config='):]
            resolved.append(f'--config={_resolve_config_value(value, base_dir)}')
            i += 1
            continue
        resolved.append(arg)
        i += 1
    return resolved


def main() -> int:
    crypto_dir = Path(__file__).resolve().parent
    repo_root = crypto_dir.parents[2]
    wasm_dir = crypto_dir / 'wasm'
    target_dir = Path(
        os.environ.get('CARGO_TARGET_DIR') or str(repo_root / 'target' / 'chrome-noise')
    )
    cargo_args = resolve_cargo_config_args(
        parse_cargo_args(os.environ.get('CARGO_ARGS') or os.environ.get('KEEVA_CARGO_ARGS', '')),
        repo_root,
    )
    cargo_bin = shutil.which('cargo') or 'cargo'
    cmd = [
        cargo_bin,
        'build',
        *cargo_args,
        '--locked',
        '--lib',
        '--release',
        '--target',
        'wasm32-unknown-unknown',
        '--target-dir',
        str(target_dir),
    ]
    subprocess.run(cmd, cwd=wasm_dir, check=True)
    built = target_dir / 'wasm32-unknown-unknown' / 'release' / 'keeva_chrome_noise.wasm'
    shutil.copy2(built, crypto_dir / 'noise.wasm')
    return 0


if __name__ == '__main__':
    sys.exit(main())
