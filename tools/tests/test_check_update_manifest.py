"""Tests for tools/update_manifest.py signing, verification, and tamper rejection."""
from __future__ import annotations

import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parents[2]
SCRIPT = REPO_ROOT / "tools" / "update_manifest.py"

EXPECTED_TARGETS = (
    ("macos-arm64", "Keeva-{version}-macos-arm64.dmg"),
    ("windows-x64", "Keeva-{version}-windows-x64-setup.exe"),
    ("linux-x64-tar", "Keeva-{version}-linux-x64.tar.gz"),
    ("linux-x64-deb", "Keeva-{version}-linux-x64.deb"),
    ("android-arm64", "Keeva-{version}-android-arm64.apk"),
)


def _generate_keypair(directory: Path, prefix: str = "key") -> tuple[Path, Path]:
    priv = directory / f"{prefix}-private.pem"
    pub = directory / f"{prefix}-public.pem"
    subprocess.run(
        ["openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", str(priv)],
        check=True,
        capture_output=True,
    )
    subprocess.run(
        ["openssl", "pkey", "-in", str(priv), "-pubout", "-out", str(pub)],
        check=True,
        capture_output=True,
    )
    return priv, pub


def _write_assets(directory: Path, version: str, keys: tuple[str, ...] | None = None) -> dict[str, tuple[int, str]]:
    directory.mkdir(parents=True, exist_ok=True)
    info: dict[str, tuple[int, str]] = {}
    for target_key, template in EXPECTED_TARGETS:
        if keys is not None and target_key not in keys:
            continue
        filename = template.format(version=version)
        data = f"synthetic-{target_key}-{version}".encode("utf-8")
        (directory / filename).write_bytes(data)
        info[target_key] = (len(data), hashlib.sha256(data).hexdigest())
    return info


def _run_cli(args: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, "-B", str(SCRIPT), *args],
        capture_output=True,
        text=True,
        env=env,
        check=False,
    )


class UpdateManifestTest(unittest.TestCase):
    def test_generate_with_file_and_verify(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            priv, pub = _generate_keypair(root)
            assets = root / "assets"
            expected = _write_assets(assets, "1.2.3")
            # Browser extension archives should be ignored and not added to manifest.
            (assets / "Keeva-1.2.3-chrome-extension.zip").write_bytes(b"chrome-zip")
            (assets / "Keeva-1.2.3-edge-extension.zip").write_bytes(b"edge-zip")
            (assets / "Keeva-1.2.3-firefox-extension.xpi").write_bytes(b"firefox-xpi")
            manifest = root / "update-manifest.json"
            release_url = "https://github.com/iamdennisme/keeva/releases/tag/v1.2.3"

            gen = _run_cli([
                "generate",
                "--version", "1.2.3",
                "--build-number", "7",
                "--assets-dir", str(assets),
                "--output", str(manifest),
                "--release-url", release_url,
                "--notes", "Signed release notes.",
                "--published-at", "2026-12-25T12:00:00Z",
                "--private-key-file", str(priv),
            ])
            self.assertEqual(gen.returncode, 0, gen.stderr)

            envelope = json.loads(manifest.read_text(encoding="utf-8"))
            self.assertEqual(envelope["schema_version"], 1)
            self.assertEqual(envelope["key_id"], "prod-2026-01")
            payload = json.loads(envelope["payload"])
            self.assertEqual(envelope["payload"], json.dumps(payload, ensure_ascii=False, separators=(",", ":"), sort_keys=True))
            self.assertEqual(payload["schema_version"], 1)
            self.assertEqual(payload["channel"], "stable")
            self.assertEqual(payload["version"], "1.2.3")
            self.assertEqual(payload["build_number"], 7)
            self.assertEqual(payload["published_at"], "2026-12-25T12:00:00Z")
            self.assertEqual(payload["release_url"], release_url)
            self.assertEqual(payload["notes"], "Signed release notes.")
            self.assertEqual(set(payload["artifacts"]), {key for key, _ in EXPECTED_TARGETS})
            for target_key, template in EXPECTED_TARGETS:
                entry = payload["artifacts"][target_key]
                size, digest = expected[target_key]
                filename = template.format(version="1.2.3")
                self.assertEqual(entry["filename"], filename)
                self.assertEqual(entry["size"], size)
                self.assertEqual(entry["sha256"], digest)
                self.assertEqual(entry["url"], f"https://github.com/iamdennisme/keeva/releases/download/v1.2.3/{filename}")

            ver = _run_cli([
                "verify",
                "--manifest", str(manifest),
                "--public-key-file", str(pub),
                "--key-id", "prod-2026-01",
            ])
            self.assertEqual(ver.returncode, 0, ver.stderr)

    def test_generate_with_env_var_notes_file_and_partial_assets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            priv, pub = _generate_keypair(root)
            assets = root / "assets"
            _write_assets(assets, "1.3.0", keys=("macos-arm64",))
            notes_file = root / "notes.md"
            notes_file.write_text("Line 1\nLine 2\n", encoding="utf-8")
            manifest = root / "update-manifest.json"

            env = dict(os.environ)
            env["KEEVA_UPDATE_SIGNING_KEY"] = priv.read_text(encoding="utf-8").strip()

            # Without --allow-partial, missing assets must fail.
            missing_res = _run_cli(
                [
                    "generate",
                    "--version", "1.3.0",
                    "--build-number", "8",
                    "--assets-dir", str(assets),
                    "--output", str(manifest),
                    "--notes-file", str(notes_file),
                    "--key-id", "test-key-02",
                ],
                env=env,
            )
            self.assertNotEqual(missing_res.returncode, 0)
            self.assertIn("Missing required release assets", missing_res.stderr)

            gen = _run_cli(
                [
                    "generate",
                    "--version", "1.3.0",
                    "--build-number", "8",
                    "--assets-dir", str(assets),
                    "--output", str(manifest),
                    "--notes-file", str(notes_file),
                    "--key-id", "test-key-02",
                    "--allow-partial",
                ],
                env=env,
            )
            self.assertEqual(gen.returncode, 0, gen.stderr)

            envelope = json.loads(manifest.read_text(encoding="utf-8"))
            self.assertEqual(envelope["key_id"], "test-key-02")
            payload = json.loads(envelope["payload"])
            self.assertEqual(payload["notes"], "Line 1\nLine 2\n")
            self.assertEqual(list(payload["artifacts"]), ["macos-arm64"])

            ver = _run_cli([
                "verify",
                "--manifest", str(manifest),
                "--public-key-file", str(pub),
                "--key-id", "test-key-02",
            ])
            self.assertEqual(ver.returncode, 0, ver.stderr)

    def test_tamper_and_wrong_key_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            priv, pub = _generate_keypair(root, "primary")
            _other_priv, other_pub = _generate_keypair(root, "other")
            assets = root / "assets"
            _write_assets(assets, "2.0.0")
            manifest = root / "update-manifest.json"

            gen = _run_cli([
                "generate",
                "--version", "2.0.0",
                "--build-number", "10",
                "--assets-dir", str(assets),
                "--output", str(manifest),
                "--private-key-file", str(priv),
            ])
            self.assertEqual(gen.returncode, 0, gen.stderr)
            original = json.loads(manifest.read_text(encoding="utf-8"))

            # Modified payload.
            bad_payload = dict(original)
            bad_payload["payload"] = original["payload"].replace("2.0.0", "2.0.1")
            bad_payload_path = root / "bad-payload.json"
            bad_payload_path.write_text(json.dumps(bad_payload), encoding="utf-8")
            self.assertNotEqual(
                _run_cli(["verify", "--manifest", str(bad_payload_path), "--public-key-file", str(pub)]).returncode,
                0,
            )

            # Modified signature.
            sig_bytes = bytearray(base64.b64decode(original["signature"]))
            sig_bytes[-1] ^= 0x01
            bad_sig = dict(original)
            bad_sig["signature"] = base64.b64encode(sig_bytes).decode("ascii")
            bad_sig_path = root / "bad-sig.json"
            bad_sig_path.write_text(json.dumps(bad_sig), encoding="utf-8")
            self.assertNotEqual(
                _run_cli(["verify", "--manifest", str(bad_sig_path), "--public-key-file", str(pub)]).returncode,
                0,
            )

            # Modified envelope key_id (even with the same valid public key).
            bad_key_id = dict(original)
            bad_key_id["key_id"] = "rotated-key-99"
            bad_key_id_path = root / "bad-key-id.json"
            bad_key_id_path.write_text(json.dumps(bad_key_id), encoding="utf-8")
            self.assertNotEqual(
                _run_cli(["verify", "--manifest", str(bad_key_id_path), "--public-key-file", str(pub)]).returncode,
                0,
            )

            # Mismatched expected --key-id.
            self.assertNotEqual(
                _run_cli([
                    "verify",
                    "--manifest", str(manifest),
                    "--public-key-file", str(pub),
                    "--key-id", "other-key",
                ]).returncode,
                0,
            )

            # Wrong public key.
            self.assertNotEqual(
                _run_cli(["verify", "--manifest", str(manifest), "--public-key-file", str(other_pub)]).returncode,
                0,
            )

    def test_missing_signing_key_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            assets = root / "assets"
            _write_assets(assets, "1.0.0")
            env = {k: v for k, v in os.environ.items() if k != "KEEVA_UPDATE_SIGNING_KEY"}
            res = _run_cli(
                [
                    "generate",
                    "--version", "1.0.0",
                    "--build-number", "1",
                    "--assets-dir", str(assets),
                    "--output", str(root / "update-manifest.json"),
                ],
                env=env,
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("KEEVA_UPDATE_SIGNING_KEY", res.stderr)

    def test_extract_notes_supports_bilingual_manifest_and_full_markdown(self) -> None:
        changelog = """# Changelog

## [1.1.2] - 2026-12-26

Full diff: https://github.com/iamdennisme/keeva/compare/v1.1.1...v1.1.2

### 中文

#### 体验优化

- **更新流程优化**：支持 `取消` 下载。

#### 问题修复

- 修复跳过后状态未复位的问题。

### English

#### Improvements

- **Update flow**: Added `cancel` support.

#### Bug fixes

- Fixed skipped state reset.

## [1.1.1] - 2026-12-25

- Older entry.
"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cl_path = root / "CHANGELOG.md"
            out_path = root / "notes.txt"
            md_path = root / "notes.md"
            single_path = root / "single.txt"
            cl_path.write_text(changelog, encoding="utf-8")

            res = _run_cli([
                "extract-notes",
                "--changelog", str(cl_path),
                "--version", "1.1.2",
                "--format", "manifest",
                "--output", str(out_path),
            ])
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(
                out_path.read_text(encoding="utf-8").strip(),
                "中文\n体验优化\n• 更新流程优化：支持 取消 下载。\n\n问题修复\n• 修复跳过后状态未复位的问题。\n\n"
                "English\nImprovements\n• Update flow: Added cancel support.\n\nBug fixes\n• Fixed skipped state reset.",
            )

            res_md = _run_cli([
                "extract-notes",
                "--changelog", str(cl_path),
                "--version", "1.1.2",
                "--format", "markdown",
                "--output", str(md_path),
            ])
            self.assertEqual(res_md.returncode, 0, res_md.stderr)
            md_text = md_path.read_text(encoding="utf-8").strip()
            self.assertIn("Full diff:", md_text)
            self.assertIn("### 中文", md_text)
            self.assertIn("#### 体验优化", md_text)
            self.assertIn("**更新流程优化**", md_text)
            self.assertIn("### English", md_text)
            self.assertNotIn("Older entry", md_text)

            res_single = _run_cli([
                "extract-notes",
                "--changelog", str(cl_path),
                "--version", "1.1.1",
                "--output", str(single_path),
            ])
            self.assertEqual(res_single.returncode, 0, res_single.stderr)
            self.assertEqual(single_path.read_text(encoding="utf-8").strip(), "• Older entry.")

            missing_out = root / "missing.txt"
            res_missing = _run_cli([
                "extract-notes",
                "--changelog", str(cl_path),
                "--version", "9.9.9",
                "--output", str(missing_out),
            ])
            self.assertEqual(res_missing.returncode, 0, res_missing.stderr)
            self.assertEqual(missing_out.read_text(encoding="utf-8"), "")


if __name__ == "__main__":
    unittest.main()
