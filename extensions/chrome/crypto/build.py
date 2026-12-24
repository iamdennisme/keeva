#!/usr/bin/env python3
"""Cross-platform build script for the Chrome extension Noise WASM binary."""
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys


def parse_cargo_args(raw: str, *, is_windows: bool | None = None) -> list[str]:
    if not raw:
        return []
    windows = os.name == 'nt' if is_windows is None else is_windows
    tokens = shlex.split(raw, posix=not windows)
    if not windows:
        return tokens
    cleaned: list[str] = []
    for token in tokens:
        if len(token) >= 2 and token[0] == token[-1] and token[0] in ('"', "'"):
            token = token[1:-1]
        cleaned.append(token)
    return cleaned


def main() -> int:
    crypto_dir = Path(__file__).resolve().parent
    wasm_dir = crypto_dir / 'wasm'
    target_dir = Path(
        os.environ.get('CARGO_TARGET_DIR') or str(crypto_dir.parents[2] / 'target' / 'chrome-noise')
    )
    cargo_args = parse_cargo_args(
        os.environ.get('CARGO_ARGS') or os.environ.get('KEEVA_CARGO_ARGS', '')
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
