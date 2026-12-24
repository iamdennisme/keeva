import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const cryptoDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../crypto');
const repoRoot = path.resolve(cryptoDir, '../../..');

test('build.py parses Windows quoted --config="..." and resolves relative --config against repo root', () => {
  const script = `
import json, sys
from pathlib import Path
sys.path.insert(0, ${JSON.stringify(cryptoDir)})
import build

repo = Path(${JSON.stringify(repoRoot)})
win_eq = build.parse_cargo_args('--config="C:\\\\path with space\\\\cargo.toml"', is_windows=True)
win_sp = build.parse_cargo_args('--config "C:\\\\path with space\\\\cargo.toml"', is_windows=True)
win_sq = build.parse_cargo_args("--config='C:\\\\path with space\\\\cargo.toml'", is_windows=True)
rel_sp = build.resolve_cargo_config_args(build.parse_cargo_args('--config config/cargo-china.toml', is_windows=False), repo)
rel_eq = build.resolve_cargo_config_args(build.parse_cargo_args('--config=config/cargo-china.toml', is_windows=False), repo)
inline = build.resolve_cargo_config_args(build.parse_cargo_args('--config net.offline=true', is_windows=False), repo)

print(json.dumps({
  "win_eq": win_eq,
  "win_sp": win_sp,
  "win_sq": win_sq,
  "rel_sp": rel_sp,
  "rel_eq": rel_eq,
  "inline": inline,
  "expected_path": str((repo / "config/cargo-china.toml").resolve()),
}))
`;
  const out = JSON.parse(execFileSync('python3', ['-B', '-c', script], { encoding: 'utf8' }));
  assert.deepEqual(out.win_eq, ['--config=C:\\path with space\\cargo.toml']);
  assert.deepEqual(out.win_sp, ['--config', 'C:\\path with space\\cargo.toml']);
  assert.deepEqual(out.win_sq, ['--config=C:\\path with space\\cargo.toml']);
  assert.deepEqual(out.rel_sp, ['--config', out.expected_path]);
  assert.deepEqual(out.rel_eq, [`--config=${out.expected_path}`]);
  assert.deepEqual(out.inline, ['--config', 'net.offline=true']);
});
