#!/usr/bin/env python3
"""Verify Android APK ABI exclusivity and 16 KB ELF/ZIP alignment."""
import argparse
from pathlib import Path
import struct
import sys
import zipfile
from zipfile import ZipFile

PAGE_SIZE_16KB = 16384
ELF_MAGIC = b'\x7fELF'
ELFCLASS64 = 2
ELFDATA2LSB = 1
EM_AARCH64 = 0xB7
PT_LOAD = 1
ELF64_EHDR_SIZE = 64
ELF64_PHDR_MIN_SIZE = 56
LOCAL_FILE_HEADER_MAGIC = b'PK\x03\x04'


def verify_elf64_arm64_alignment(blob: bytes, name: str) -> int:
    if len(blob) < ELF64_EHDR_SIZE or blob[:4] != ELF_MAGIC or blob[4] != ELFCLASS64:
        raise ValueError(f'Invalid ELF64 library: {name}')
    if blob[5] != ELFDATA2LSB:
        raise ValueError(f'Unsupported ELF endianness (EI_DATA={blob[5]}): {name}')
    e_machine = struct.unpack_from('<H', blob, 18)[0]
    if e_machine != EM_AARCH64:
        raise ValueError(f'Unexpected ELF machine ({e_machine:#x}, expected 0xB7): {name}')
    e_phoff = struct.unpack_from('<Q', blob, 32)[0]
    e_phentsize, e_phnum = struct.unpack_from('<HH', blob, 54)
    if e_phnum == 0:
        raise ValueError(f'{name} has no program headers')
    if e_phentsize < ELF64_PHDR_MIN_SIZE:
        raise ValueError(f'{name} invalid e_phentsize={e_phentsize}')
    ph_end = e_phoff + e_phnum * e_phentsize
    if e_phoff < ELF64_EHDR_SIZE or ph_end > len(blob):
        raise ValueError(
            f'{name} program header table out of bounds ({e_phoff}..{ph_end} > {len(blob)})'
        )
    pt_load_checked = 0
    for idx in range(e_phnum):
        off = e_phoff + idx * e_phentsize
        p_type = struct.unpack_from('<I', blob, off)[0]
        if p_type != PT_LOAD:
            continue
        p_align = struct.unpack_from('<Q', blob, off + 48)[0]
        pt_load_checked += 1
        if p_align < PAGE_SIZE_16KB or (p_align & (p_align - 1)) != 0:
            raise ValueError(
                f'{name} PT_LOAD p_align={p_align} is not >= {PAGE_SIZE_16KB} (16 KB)'
            )
    if pt_load_checked == 0:
        raise ValueError(f'{name} has no PT_LOAD segments')
    return pt_load_checked


def verify_apk_16kb_alignment(
    apk_path: Path | str,
    *,
    expected_abi: str = 'arm64-v8a',
) -> tuple[list[str], int]:
    path = Path(apk_path)
    with path.open('rb') as raw_stream:
        with ZipFile(raw_stream) as archive:
            abis = sorted({
                name.split('/')[1]
                for name in archive.namelist()
                if name.startswith('lib/') and len(name.split('/')) > 2
            })
            if abis != [expected_abi]:
                raise ValueError(f'Unexpected APK ABIs: {abis}')
            prefix = f'lib/{expected_abi}/'
            so_entries = [
                info for info in archive.infolist()
                if info.filename.startswith(prefix) and info.filename.endswith('.so')
            ]
            if not so_entries:
                raise ValueError(f'APK contains no {expected_abi} native libraries')
            for info in so_entries:
                blob = archive.read(info)
                verify_elf64_arm64_alignment(blob, info.filename)
                if info.compress_type == zipfile.ZIP_STORED:
                    raw_stream.seek(info.header_offset)
                    header = raw_stream.read(30)
                    if len(header) != 30 or header[:4] != LOCAL_FILE_HEADER_MAGIC:
                        raise ValueError(f'{info.filename} has invalid ZIP local file header')
                    name_len, extra_len = struct.unpack_from('<HH', header, 26)
                    data_offset = info.header_offset + 30 + name_len + extra_len
                    if data_offset % PAGE_SIZE_16KB != 0:
                        raise ValueError(
                            f'{info.filename} uncompressed ZIP offset {data_offset} is not 16 KB aligned'
                        )
    return abis, len(so_entries)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('apk', help='Path to Android APK file')
    args = parser.parse_args(argv)
    try:
        abis, count = verify_apk_16kb_alignment(args.apk)
    except (OSError, ValueError, zipfile.BadZipFile) as error:
        print(f'16 KB alignment check failed: {error}', file=sys.stderr)
        return 1
    print('APK ABIs:', abis)
    print(f'Verified 16 KB ELF alignment on {count} arm64-v8a libraries')
    return 0


if __name__ == '__main__':
    sys.exit(main())
