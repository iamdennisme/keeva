#!/usr/bin/env python3
"""Generate and verify ECDSA P-256 signed Keeva update manifests.

Matches crates/keeva_core/src/update/manifest.rs exactly.
"""
from __future__ import annotations

import argparse
import base64
import binascii
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

MANIFEST_ENVELOPE_VERSION = 1
MANIFEST_PAYLOAD_VERSION = 1
MANIFEST_DOMAIN_PREFIX = b"keeva-update-manifest-v1\n"
MAX_MANIFEST_BYTES = 512 * 1024
MAX_NOTES_BYTES = 16 * 1024
MAX_ARTIFACTS = 16
DEFAULT_UPDATE_MAX_BYTES = 256 * 1024 * 1024
MAX_BUILD_NUMBER = (1 << 64) - 1
DEFAULT_KEY_ID = "prod-2026-01"
GITHUB_RELEASE_HOST = "github.com"
DEFAULT_RELEASE_REPO = "iamdennisme/keeva"
ENV_SIGNING_KEY = "KEEVA_UPDATE_SIGNING_KEY"
HASH_CHUNK_BYTES = 1024 * 1024

TARGETS: tuple[tuple[str, str], ...] = (
    ("macos-arm64", "Keeva-{version}-macos-arm64.dmg"),
    ("windows-x64", "Keeva-{version}-windows-x64-setup.exe"),
    ("linux-x64-tar", "Keeva-{version}-linux-x64.tar.gz"),
    ("linux-x64-deb", "Keeva-{version}-linux-x64.deb"),
    ("android-arm64", "Keeva-{version}-android-arm64.apk"),
)
TARGET_FILENAMES = dict(TARGETS)

ENVELOPE_FIELDS = frozenset({"schema_version", "key_id", "payload", "signature"})
PAYLOAD_FIELDS = frozenset({
    "schema_version",
    "channel",
    "version",
    "build_number",
    "published_at",
    "release_url",
    "notes",
    "artifacts",
})
ARTIFACT_FIELDS = frozenset({"url", "filename", "size", "sha256"})

_HEX64_RE = re.compile(r"^[0-9a-f]{64}$")
_RELEASE_TAG_PATH_RE = re.compile(r"^/([^/]+/[^/]+)/releases/tag/([^/]+)$")
_SAFE_FILENAME_RE = re.compile(r"^[A-Za-z0-9._-]+$")


class ManifestError(ValueError):
    """Raised when manifest inputs, format, or signatures are invalid."""


def _parse_semver_component(part: str) -> int:
    if not part or not part.isascii() or not part.isdigit():
        raise ManifestError(f"Invalid version component: {part!r}")
    if len(part) > 1 and part.startswith("0"):
        raise ManifestError(f"Leading zero in version component: {part!r}")
    return int(part)


def validate_version(version: str) -> str:
    parts = version.split(".")
    if len(parts) != 3:
        raise ManifestError(f"Expected X.Y.Z SemVer version, got {version!r}")
    for part in parts:
        _parse_semver_component(part)
    return version


def validate_key_id(key_id: str) -> str:
    if not key_id or len(key_id) > 64:
        raise ManifestError("key_id must be 1..64 printable ASCII characters")
    if any(not (33 <= ord(ch) <= 126) for ch in key_id):
        raise ManifestError("key_id must contain only graphic ASCII characters")
    return key_id


def validate_published_at(published_at: str) -> str:
    if not published_at or len(published_at) > 64:
        raise ManifestError("published_at must be 1..64 characters")
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in published_at):
        raise ManifestError("published_at must not contain control characters")
    return published_at


def validate_github_https_url(raw: str, label: str = "URL") -> str:
    if not raw or len(raw) > 1024 or any(ord(ch) < 32 or ord(ch) == 127 for ch in raw):
        raise ManifestError(f"Invalid {label}: {raw!r}")
    if not raw.startswith(f"https://{GITHUB_RELEASE_HOST}/"):
        raise ManifestError(f"{label} must start with https://{GITHUB_RELEASE_HOST}/: {raw!r}")
    parsed = urlsplit(raw)
    if (
        parsed.scheme != "https"
        or parsed.username is not None
        or parsed.password is not None
        or parsed.port is not None
        or parsed.query != ""
        or parsed.fragment != ""
        or (parsed.hostname or "").lower() != GITHUB_RELEASE_HOST
        or (parsed.hostname or "") != GITHUB_RELEASE_HOST
    ):
        raise ManifestError(f"{label} must be a canonical https://{GITHUB_RELEASE_HOST}/ URL without credentials, port, query, or fragment: {raw!r}")
    return raw


def is_safe_filename(name: str) -> bool:
    return (
        bool(name)
        and len(name) <= 160
        and "/" not in name
        and "\\" not in name
        and "\0" not in name
        and name not in (".", "..")
        and ".." not in name
        and _SAFE_FILENAME_RE.fullmatch(name) is not None
    )


def derive_download_base_url(release_url: str, *, expected_version: str | None = None) -> str:
    parsed = urlsplit(validate_github_https_url(release_url, "release_url"))
    match = _RELEASE_TAG_PATH_RE.fullmatch(parsed.path)
    if match is None:
        raise ManifestError(
            f"release_url must match https://{GITHUB_RELEASE_HOST}/{DEFAULT_RELEASE_REPO}/releases/tag/<tag>, got {release_url!r}"
        )
    repo, tag = match.groups()
    if repo != DEFAULT_RELEASE_REPO:
        raise ManifestError(f"release_url repo {repo!r} must match {DEFAULT_RELEASE_REPO!r}")
    if expected_version is not None and tag != f"v{expected_version}":
        raise ManifestError(f"release_url tag {tag!r} must match 'v{expected_version}'")
    return f"https://{GITHUB_RELEASE_HOST}/{repo}/releases/download/{tag}"


def signing_message(key_id: str, payload: str) -> bytes:
    return MANIFEST_DOMAIN_PREFIX + key_id.encode("utf-8") + b"\n" + payload.encode("utf-8")


def sha256_file(path: Path) -> tuple[int, str]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as stream:
        while True:
            chunk = stream.read(HASH_CHUNK_BYTES)
            if not chunk:
                break
            digest.update(chunk)
            size += len(chunk)
    return size, digest.hexdigest()


def _write_private_file(path: Path, data: bytes) -> None:
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
    except Exception:
        try:
            path.unlink()
        except OSError:
            pass
        raise


def _run_openssl(args: list[str], action: str) -> None:
    proc = subprocess.run(
        ["openssl", *args],
        capture_output=True,
        text=False,
        check=False,
    )
    if proc.returncode != 0:
        detail = proc.stderr.decode("utf-8", errors="replace").strip()
        raise ManifestError(f"openssl {action} failed ({proc.returncode}): {detail or 'unknown error'}")


def _validate_artifact(key: str, entry: object, version: str) -> None:
    if not isinstance(entry, dict) or set(entry) != ARTIFACT_FIELDS:
        raise ManifestError(f"Invalid artifact entry fields for {key!r}")
    url = entry["url"]
    filename = entry["filename"]
    size = entry["size"]
    sha256 = entry["sha256"]
    if not isinstance(url, str):
        raise ManifestError(f"Artifact {key!r} url must be a string")
    parsed_url = urlsplit(validate_github_https_url(url, f"artifact {key!r} url"))
    if not isinstance(filename, str) or not is_safe_filename(filename):
        raise ManifestError(f"Artifact {key!r} filename is invalid: {filename!r}")
    if key in TARGET_FILENAMES:
        expected = TARGET_FILENAMES[key].format(version=version)
        if filename != expected:
            raise ManifestError(f"Artifact {key!r} filename {filename!r} != expected {expected!r}")
    expected_path = f"/{DEFAULT_RELEASE_REPO}/releases/download/v{version}/{filename}"
    if parsed_url.path != expected_path:
        raise ManifestError(f"Artifact {key!r} url path {parsed_url.path!r} != expected {expected_path!r}")
    if type(size) is not int or size <= 0 or size > DEFAULT_UPDATE_MAX_BYTES:
        raise ManifestError(f"Artifact {key!r} size out of range: {size!r}")
    if not isinstance(sha256, str) or _HEX64_RE.fullmatch(sha256) is None:
        raise ManifestError(f"Artifact {key!r} sha256 must be 64 lowercase hex characters")


def validate_payload(payload: object) -> dict:
    if not isinstance(payload, dict) or set(payload) != PAYLOAD_FIELDS:
        raise ManifestError("Invalid manifest payload fields")
    if type(payload["schema_version"]) is not int or payload["schema_version"] != MANIFEST_PAYLOAD_VERSION:
        raise ManifestError(f"Unsupported payload schema_version: {payload['schema_version']!r}")
    if payload["channel"] != "stable":
        raise ManifestError(f"Unsupported channel: {payload['channel']!r}")
    if not isinstance(payload["version"], str):
        raise ManifestError("Payload version must be a string")
    version = validate_version(payload["version"])
    if type(payload["build_number"]) is not int or payload["build_number"] < 1 or payload["build_number"] > MAX_BUILD_NUMBER:
        raise ManifestError(f"Invalid build_number: {payload['build_number']!r}")
    if not isinstance(payload["published_at"], str):
        raise ManifestError("published_at must be a string")
    validate_published_at(payload["published_at"])
    if not isinstance(payload["notes"], str) or len(payload["notes"].encode("utf-8")) > MAX_NOTES_BYTES:
        raise ManifestError(f"notes must be UTF-8 text of at most {MAX_NOTES_BYTES} bytes")
    if not isinstance(payload["release_url"], str):
        raise ManifestError("release_url must be a string")
    derive_download_base_url(payload["release_url"], expected_version=version)
    artifacts = payload["artifacts"]
    if not isinstance(artifacts, dict) or not artifacts or len(artifacts) > MAX_ARTIFACTS:
        raise ManifestError("artifacts must be a non-empty object with at most 16 entries")
    for key, entry in artifacts.items():
        if not isinstance(key, str) or not key:
            raise ManifestError(f"Invalid artifact key: {key!r}")
        _validate_artifact(key, entry, version)
    return payload


def build_payload(
    *,
    version: str,
    build_number: int,
    assets_dir: Path,
    release_url: str,
    notes: str,
    published_at: str,
    allow_partial: bool,
) -> dict:
    validate_version(version)
    if build_number < 1 or build_number > MAX_BUILD_NUMBER:
        raise ManifestError(f"build_number must be 1..{MAX_BUILD_NUMBER}, got {build_number}")
    validate_published_at(published_at)
    if len(notes.encode("utf-8")) > MAX_NOTES_BYTES:
        raise ManifestError(f"notes exceeds {MAX_NOTES_BYTES} UTF-8 bytes")
    download_base = derive_download_base_url(release_url, expected_version=version)
    if not assets_dir.is_dir():
        raise ManifestError(f"Assets directory does not exist: {assets_dir}")

    artifacts: dict[str, dict] = {}
    missing: list[str] = []
    for key, template in TARGETS:
        filename = template.format(version=version)
        asset_path = assets_dir / filename
        if not asset_path.is_file():
            missing.append(filename)
            continue
        size, digest = sha256_file(asset_path)
        if size == 0 or size > DEFAULT_UPDATE_MAX_BYTES:
            raise ManifestError(f"Asset {filename} size {size} out of bounds (1..{DEFAULT_UPDATE_MAX_BYTES})")
        artifacts[key] = {
            "url": f"{download_base}/{filename}",
            "filename": filename,
            "size": size,
            "sha256": digest,
        }

    if not allow_partial and missing:
        raise ManifestError(f"Missing required release assets in {assets_dir}: {', '.join(missing)}")
    if not artifacts:
        raise ManifestError(f"No recognized release assets found in {assets_dir}")

    payload = {
        "schema_version": MANIFEST_PAYLOAD_VERSION,
        "channel": "stable",
        "version": version,
        "build_number": build_number,
        "published_at": published_at,
        "release_url": release_url,
        "notes": notes,
        "artifacts": artifacts,
    }
    return validate_payload(payload)


def sign_manifest(
    *,
    payload: dict,
    key_id: str,
    private_key_file: Path | None,
) -> dict:
    validate_key_id(key_id)
    payload_json = json.dumps(payload, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    message = signing_message(key_id, payload_json)

    with tempfile.TemporaryDirectory(prefix="keeva-manifest-sign-") as tmp:
        tmp_dir = Path(tmp)
        if private_key_file is not None:
            if not private_key_file.is_file():
                raise ManifestError(f"Private key file not found: {private_key_file}")
            key_path = private_key_file
        else:
            env_key = os.environ.get(ENV_SIGNING_KEY, "")
            if not env_key.strip():
                raise ManifestError(f"Provide --private-key-file or set {ENV_SIGNING_KEY}")
            key_path = tmp_dir / "signing.pem"
            _write_private_file(key_path, (env_key.strip() + "\n").encode("utf-8"))

        msg_path = tmp_dir / "message.bin"
        sig_path = tmp_dir / "signature.der"
        msg_path.write_bytes(message)
        _run_openssl(
            ["dgst", "-sha256", "-sign", str(key_path), "-out", str(sig_path), str(msg_path)],
            "sign",
        )
        sig_b64 = base64.b64encode(sig_path.read_bytes()).decode("ascii")

    return {
        "schema_version": MANIFEST_ENVELOPE_VERSION,
        "key_id": key_id,
        "payload": payload_json,
        "signature": sig_b64,
    }


def verify_manifest_file(
    *,
    manifest_path: Path,
    public_key_file: Path,
    expected_key_id: str | None = None,
) -> dict:
    if not manifest_path.is_file():
        raise ManifestError(f"Manifest file not found: {manifest_path}")
    if not public_key_file.is_file():
        raise ManifestError(f"Public key file not found: {public_key_file}")
    if expected_key_id is not None:
        validate_key_id(expected_key_id)

    raw = manifest_path.read_bytes()
    if len(raw) > MAX_MANIFEST_BYTES:
        raise ManifestError(f"Manifest exceeds {MAX_MANIFEST_BYTES} bytes")

    try:
        envelope = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ManifestError(f"Invalid manifest envelope JSON: {error}") from error

    if not isinstance(envelope, dict) or set(envelope) != ENVELOPE_FIELDS:
        raise ManifestError("Invalid manifest envelope fields")
    if type(envelope["schema_version"]) is not int or envelope["schema_version"] != MANIFEST_ENVELOPE_VERSION:
        raise ManifestError(f"Unsupported envelope schema_version: {envelope['schema_version']!r}")
    key_id = envelope["key_id"]
    payload_str = envelope["payload"]
    sig_str = envelope["signature"]
    if not isinstance(key_id, str) or not isinstance(payload_str, str) or not isinstance(sig_str, str):
        raise ManifestError("Envelope key_id, payload, and signature must be strings")
    validate_key_id(key_id)
    if expected_key_id is not None and key_id != expected_key_id:
        raise ManifestError(f"Manifest key_id {key_id!r} does not match expected {expected_key_id!r}")

    try:
        sig_bytes = base64.b64decode(sig_str.strip(), validate=True)
    except (binascii.Error, ValueError) as error:
        raise ManifestError(f"Invalid base64 signature encoding: {error}") from error

    message = signing_message(key_id, payload_str)
    with tempfile.TemporaryDirectory(prefix="keeva-manifest-verify-") as tmp:
        tmp_dir = Path(tmp)
        msg_path = tmp_dir / "message.bin"
        sig_path = tmp_dir / "signature.der"
        msg_path.write_bytes(message)
        sig_path.write_bytes(sig_bytes)
        _run_openssl(
            ["dgst", "-sha256", "-verify", str(public_key_file), "-signature", str(sig_path), str(msg_path)],
            "verify",
        )

    try:
        payload = json.loads(payload_str)
    except json.JSONDecodeError as error:
        raise ManifestError(f"Invalid payload JSON: {error}") from error

    return validate_payload(payload)


def _cmd_generate(args: argparse.Namespace) -> int:
    version = validate_version(args.version)
    release_url = args.release_url or f"https://{GITHUB_RELEASE_HOST}/{DEFAULT_RELEASE_REPO}/releases/tag/v{version}"
    published_at = args.published_at or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    if args.notes_file is not None:
        notes_path = Path(args.notes_file)
        if not notes_path.is_file():
            raise ManifestError(f"Notes file not found: {notes_path}")
        notes = notes_path.read_text(encoding="utf-8")
    else:
        notes = args.notes if args.notes is not None else ""

    payload = build_payload(
        version=version,
        build_number=args.build_number,
        assets_dir=Path(args.assets_dir),
        release_url=release_url,
        notes=notes,
        published_at=published_at,
        allow_partial=args.allow_partial,
    )
    envelope = sign_manifest(
        payload=payload,
        key_id=args.key_id,
        private_key_file=Path(args.private_key_file) if args.private_key_file else None,
    )
    encoded = (json.dumps(envelope, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    if len(encoded) > MAX_MANIFEST_BYTES:
        raise ManifestError(f"Generated manifest exceeds {MAX_MANIFEST_BYTES} bytes")

    output_path = Path(args.output)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(encoded)
    print(f"Generated signed manifest {output_path} (v{version}+{args.build_number}, key_id={args.key_id}, {len(payload['artifacts'])} artifacts)")
    return 0


def _extract_version_section(changelog_text: str, version: str) -> list[str]:
    """Return raw lines inside the ## [X.Y.Z] section of CHANGELOG.md."""
    header_re = re.compile(rf"^##\s+\[{re.escape(version)}\](?:\s|$).*$")
    lines = changelog_text.splitlines()
    start = None
    for idx, line in enumerate(lines):
        if header_re.match(line.strip()):
            start = idx + 1
            break
    if start is None:
        return []
    section: list[str] = []
    for line in lines[start:]:
        if line.startswith("## "):
            break
        section.append(line)
    return section


def extract_release_markdown(changelog_text: str, version: str) -> str:
    """Extract the full bilingual Markdown body for X.Y.Z from CHANGELOG.md."""
    return "\n".join(_extract_version_section(changelog_text, version)).strip()


def _normalize_notes_lines(lines: list[str]) -> list[str]:
    out: list[str] = []
    pending_heading: str | None = None
    for raw in lines:
        stripped = raw.strip()
        if not stripped or stripped.startswith("Full diff:"):
            continue
        if stripped.startswith("#### "):
            heading = stripped[5:].strip()
            pending_heading = heading or None
            continue
        if stripped.startswith("#"):
            continue
        if stripped.startswith(("- ", "* ")):
            text = stripped[2:].strip()
        else:
            text = stripped
        text = re.sub(r"\*\*(.+?)\*\*", r"\1", text)
        text = text.replace("`", "")
        if pending_heading is not None:
            if out:
                out.append("")
            out.append(pending_heading)
            pending_heading = None
        out.append(f"• {text}")
    return out


def _truncate_lines_to_bytes(lines: list[str], budget: int) -> list[str]:
    truncated: list[str] = []
    used = 0
    for item in lines:
        encoded_len = len(item.encode("utf-8")) + (1 if truncated else 0)
        if used + encoded_len > budget:
            break
        truncated.append(item)
        used += encoded_len
    while truncated and not truncated[-1].strip().startswith("• "):
        truncated.pop()
    return truncated


def extract_changelog_notes(changelog_text: str, version: str) -> str:
    """Extract plain-text release notes for update-manifest.json, preserving groups and bilingual sections."""
    section = _extract_version_section(changelog_text, version)
    if not section:
        return ""

    zh_lines: list[str] = []
    en_lines: list[str] = []
    current: str | None = None
    for line in section:
        stripped = line.strip()
        if stripped.startswith("### "):
            if stripped == "### 中文":
                current = "zh"
            elif stripped == "### English":
                current = "en"
            else:
                current = None
            continue
        if current == "zh":
            zh_lines.append(line)
        elif current == "en":
            en_lines.append(line)

    zh_formatted = _normalize_notes_lines(zh_lines)
    en_formatted = _normalize_notes_lines(en_lines)
    if zh_formatted and en_formatted:
        full_output = "中文\n" + "\n".join(zh_formatted) + "\n\nEnglish\n" + "\n".join(en_formatted)
        if len(full_output.encode("utf-8")) <= MAX_NOTES_BYTES:
            return full_output
        overhead = len("中文\n\n\nEnglish\n".encode("utf-8"))
        remaining = max(0, MAX_NOTES_BYTES - overhead)
        zh_budget = remaining // 2
        trimmed_zh = _truncate_lines_to_bytes(zh_formatted, zh_budget)
        zh_used = len("\n".join(trimmed_zh).encode("utf-8"))
        trimmed_en = _truncate_lines_to_bytes(en_formatted, remaining - zh_used)
        en_used = len("\n".join(trimmed_en).encode("utf-8"))
        if zh_used + en_used < remaining:
            trimmed_zh = _truncate_lines_to_bytes(zh_formatted, remaining - en_used)
        parts: list[str] = []
        if trimmed_zh:
            parts.append("中文\n" + "\n".join(trimmed_zh))
        if trimmed_en:
            parts.append("English\n" + "\n".join(trimmed_en))
        return "\n\n".join(parts).strip()

    source_lines = zh_formatted or en_formatted or _normalize_notes_lines(section)
    output = "\n".join(source_lines).strip()
    if len(output.encode("utf-8")) <= MAX_NOTES_BYTES:
        return output
    return "\n".join(_truncate_lines_to_bytes(source_lines, MAX_NOTES_BYTES)).strip()


def _cmd_extract_notes(args: argparse.Namespace) -> int:
    changelog_path = Path(args.changelog)
    notes = ""
    if changelog_path.is_file():
        text = changelog_path.read_text(encoding="utf-8")
        version = validate_version(args.version)
        if args.format == "markdown":
            notes = extract_release_markdown(text, version)
        else:
            notes = extract_changelog_notes(text, version)
    output_path = Path(args.output)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text((notes + "\n") if notes else "", encoding="utf-8")
    return 0


def _cmd_verify(args: argparse.Namespace) -> int:
    payload = verify_manifest_file(
        manifest_path=Path(args.manifest),
        public_key_file=Path(args.public_key_file),
        expected_key_id=args.key_id,
    )
    print(f"Verified manifest v{payload['version']}+{payload['build_number']} ({len(payload['artifacts'])} artifacts)")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Generate and verify signed Keeva update manifests.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    gen = subparsers.add_parser("generate", help="Generate and sign update-manifest.json")
    gen.add_argument("--version", required=True, help="Release SemVer version (X.Y.Z)")
    gen.add_argument("--build-number", required=True, type=int, help="Positive integer build number")
    gen.add_argument("--assets-dir", required=True, help="Directory containing release artifacts")
    gen.add_argument("--output", required=True, help="Output path for update-manifest.json")
    gen.add_argument("--release-url", default=None, help="GitHub release tag URL")
    notes_group = gen.add_mutually_exclusive_group()
    notes_group.add_argument("--notes", default=None, help="Release notes text")
    notes_group.add_argument("--notes-file", default=None, help="Path to UTF-8 release notes file")
    gen.add_argument("--key-id", default=DEFAULT_KEY_ID, help=f"Signing key ID (default: {DEFAULT_KEY_ID})")
    gen.add_argument("--published-at", default=None, help="UTC ISO-8601 timestamp (default: now)")
    gen.add_argument("--private-key-file", default=None, help=f"PEM P-256 private key file (or set {ENV_SIGNING_KEY})")
    gen.add_argument("--allow-partial", action="store_true", help="Allow fewer than all 5 app release artifacts")
    gen.set_defaults(handler=_cmd_generate)

    ver = subparsers.add_parser("verify", help="Verify update-manifest.json")
    ver.add_argument("--manifest", required=True, help="Path to update-manifest.json")
    ver.add_argument("--public-key-file", required=True, help="PEM SPKI P-256 public key file")
    ver.add_argument("--key-id", default=None, help="Optional expected key_id")
    ver.set_defaults(handler=_cmd_verify)

    ext = subparsers.add_parser("extract-notes", help="Extract release notes for a version from CHANGELOG.md")
    ext.add_argument("--changelog", required=True, help="Path to CHANGELOG.md")
    ext.add_argument("--version", required=True, help="Release SemVer version (X.Y.Z)")
    ext.add_argument("--format", choices=("manifest", "markdown"), default="manifest", help="Output format")
    ext.add_argument("--output", required=True, help="Output file path for extracted UTF-8 notes")
    ext.set_defaults(handler=_cmd_extract_notes)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.handler(args)
    except ManifestError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
