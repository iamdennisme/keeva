"""Authenticode-safe PE overlay archive (`KVINST01`) packer/reader matching Rust `payload.rs`."""
from __future__ import annotations

import gzip
import hashlib
import io
import json
from pathlib import Path
import struct

PAYLOAD_MAGIC = b'KVINST01'
FOOTER_FMT = '<QQ32s8s'
FOOTER_LEN = struct.calcsize(FOOTER_FMT)
EMBEDDED_UI_ENTRY = '__keeva_installer_ui__.html'


def validate_relative_path(rel_path: str) -> str:
    if not rel_path or rel_path.startswith(('/', '\\')) or ':' in rel_path:
        raise ValueError(f'Invalid payload relative path: {rel_path!r}')
    if any(ord(ch) < 32 for ch in rel_path):
        raise ValueError(f'Control character in payload path: {rel_path!r}')
    normalized = rel_path.replace('\\', '/')
    parts = normalized.split('/')
    if any(part in ('', '.', '..') for part in parts):
        raise ValueError(f'Traversal segment in payload path: {rel_path!r}')
    return normalized


def _pe_security_table_offset(exe_bytes: bytes) -> int | None:
    if len(exe_bytes) < 0x40 or exe_bytes[0:2] != b'MZ':
        return None
    pe_offset = struct.unpack_from('<I', exe_bytes, 0x3C)[0]
    if len(exe_bytes) < pe_offset + 24 or exe_bytes[pe_offset:pe_offset + 4] != b'PE\x00\x00':
        return None
    opt_offset = pe_offset + 24
    magic = struct.unpack_from('<H', exe_bytes, opt_offset)[0]
    if magic == 0x010B:
        num_rva_rel, data_dir_rel = 92, 96
    elif magic == 0x020B:
        num_rva_rel, data_dir_rel = 108, 112
    else:
        return None
    if len(exe_bytes) < opt_offset + data_dir_rel + 40:
        return None
    num_rva = struct.unpack_from('<I', exe_bytes, opt_offset + num_rva_rel)[0]
    if num_rva <= 4:
        return None
    cert_offset, cert_size = struct.unpack_from('<II', exe_bytes, opt_offset + data_dir_rel + 32)
    if cert_offset == 0 or cert_size == 0 or cert_offset > len(exe_bytes):
        return None
    return cert_offset


def find_overlay_end(exe_bytes: bytes) -> int:
    candidate_end = _pe_security_table_offset(exe_bytes)
    if candidate_end is None:
        candidate_end = len(exe_bytes)
    for pad in range(8):
        if candidate_end < FOOTER_LEN + pad:
            break
        end = candidate_end - pad
        if pad > 0 and any(b != 0 for b in exe_bytes[end:candidate_end]):
            break
        if exe_bytes[end - 8:end] == PAYLOAD_MAGIC:
            return end
    raise ValueError('Missing KVINST01 payload footer')


def pack_payload_onto_stub(
    stub_path: Path,
    output_path: Path,
    *,
    app_name: str,
    app_id: str,
    version: str,
    build_number: str,
    arch: str,
    ui_html: bytes,
    bundle_files: list[tuple[str, bytes]],
) -> None:
    entries_data: list[tuple[str, bytes]] = [(EMBEDDED_UI_ENTRY, ui_html)]
    for rel_path, data in sorted(bundle_files, key=lambda item: item[0]):
        entries_data.append((validate_relative_path(rel_path), data))

    manifest = {
        'app_name': app_name,
        'app_id': app_id,
        'version': version,
        'build_number': build_number,
        'arch': arch,
        'files': [
            {
                'path': rel_path,
                'size': len(data),
                'sha256': hashlib.sha256(data).hexdigest(),
            }
            for rel_path, data in entries_data
        ],
    }
    manifest_bytes = json.dumps(manifest, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    raw_stream = io.BytesIO()
    raw_stream.write(struct.pack('<I', len(manifest_bytes)))
    raw_stream.write(manifest_bytes)
    for _, data in entries_data:
        raw_stream.write(data)

    gz_buf = io.BytesIO()
    with gzip.GzipFile(filename='', mode='wb', fileobj=gz_buf, mtime=0) as gz:
        gz.write(raw_stream.getvalue())
    gz_bytes = gz_buf.getvalue()

    stub_bytes = stub_path.read_bytes()
    footer = struct.pack(
        FOOTER_FMT,
        len(stub_bytes),
        len(gz_bytes),
        hashlib.sha256(gz_bytes).digest(),
        PAYLOAD_MAGIC,
    )
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(stub_bytes + gz_bytes + footer)


def read_payload(exe_bytes: bytes) -> tuple[dict, dict[str, bytes]]:
    end = find_overlay_end(exe_bytes)
    payload_offset, payload_len, expected_sha, magic = struct.unpack_from(
        FOOTER_FMT, exe_bytes, end - FOOTER_LEN
    )
    if magic != PAYLOAD_MAGIC or payload_offset + payload_len != end - FOOTER_LEN:
        raise ValueError('Corrupt KVINST01 footer')
    gz_bytes = exe_bytes[payload_offset:payload_offset + payload_len]
    if hashlib.sha256(gz_bytes).digest() != expected_sha:
        raise ValueError('KVINST01 payload SHA-256 mismatch')
    raw = gzip.decompress(gz_bytes)
    manifest_len = struct.unpack_from('<I', raw, 0)[0]
    pos = 4
    manifest = json.loads(raw[pos:pos + manifest_len].decode('utf-8'))
    pos += manifest_len
    files: dict[str, bytes] = {}
    for entry in manifest['files']:
        rel = validate_relative_path(entry['path'])
        size = int(entry['size'])
        blob = raw[pos:pos + size]
        if len(blob) != size or hashlib.sha256(blob).hexdigest() != entry['sha256']:
            raise ValueError(f'Corrupt payload entry: {rel}')
        files[rel] = blob
        pos += size
    if pos != len(raw):
        raise ValueError('Trailing bytes inside KVINST01 payload')
    return manifest, files
