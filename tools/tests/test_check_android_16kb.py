"""Unit tests for tools/android/check_16kb_alignment.py."""
from contextlib import redirect_stderr, redirect_stdout
import io
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zipfile

REPO_ROOT = Path(__file__).resolve().parents[2]
ANDROID_TOOLS = REPO_ROOT / 'tools' / 'android'
if str(ANDROID_TOOLS) not in sys.path:
    sys.path.insert(0, str(ANDROID_TOOLS))

import check_16kb_alignment as check


def build_elf64(
    *,
    ei_data: int = check.ELFDATA2LSB,
    e_machine: int = check.EM_AARCH64,
    e_phoff: int = 64,
    e_phentsize: int = 56,
    p_type: int = check.PT_LOAD,
    p_align: int = check.PAGE_SIZE_16KB,
    e_phnum: int = 1,
) -> bytes:
    ehdr = bytearray(64)
    ehdr[0:4] = b'\x7fELF'
    ehdr[4] = 2  # ELFCLASS64
    ehdr[5] = ei_data
    ehdr[6] = 1  # EV_CURRENT
    struct.pack_into('<H', ehdr, 16, 3)  # ET_DYN
    struct.pack_into('<H', ehdr, 18, e_machine)
    struct.pack_into('<I', ehdr, 20, 1)  # EV_CURRENT
    struct.pack_into('<Q', ehdr, 32, e_phoff)
    struct.pack_into('<H', ehdr, 52, 64)  # e_ehsize
    struct.pack_into('<HH', ehdr, 54, e_phentsize, e_phnum)

    phdr = bytearray(e_phentsize * e_phnum)
    if e_phnum > 0 and e_phentsize >= 56:
        struct.pack_into('<I', phdr, 0, p_type)
        struct.pack_into('<Q', phdr, 48, p_align)
    if e_phoff >= 64:
        return bytes(ehdr) + b'\x00' * (e_phoff - 64) + bytes(phdr)
    return bytes(ehdr) + bytes(phdr)


def write_apk(
    apk_path: Path,
    member_name: str,
    payload: bytes,
    *,
    compress_type: int = zipfile.ZIP_STORED,
    align_zip_data: bool = False,
) -> None:
    with zipfile.ZipFile(apk_path, 'w') as archive:
        info = zipfile.ZipInfo(member_name)
        info.compress_type = compress_type
        if align_zip_data and compress_type == zipfile.ZIP_STORED:
            header_size = 30 + len(member_name.encode('utf-8'))
            pad = (-header_size) % check.PAGE_SIZE_16KB
            info.extra = b'\x00' * pad
        archive.writestr(info, payload)


class Android16KbAlignmentTests(unittest.TestCase):
    def test_aligned_stored_apk_passes_helper_and_cli(self):
        elf = build_elf64(p_align=check.PAGE_SIZE_16KB)
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / 'aligned.apk'
            write_apk(apk, 'lib/arm64-v8a/libkeeva_facade.so', elf, align_zip_data=True)
            abis, count = check.verify_apk_16kb_alignment(apk)
            self.assertEqual(abis, ['arm64-v8a'])
            self.assertEqual(count, 1)
            stdout = io.StringIO()
            with redirect_stdout(stdout):
                self.assertEqual(check.main([str(apk)]), 0)
            self.assertIn('Verified 16 KB ELF alignment on 1 arm64-v8a libraries', stdout.getvalue())

    def test_aligned_deflated_apk_passes(self):
        elf = build_elf64(p_align=check.PAGE_SIZE_16KB * 4)
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / 'deflated.apk'
            write_apk(apk, 'lib/arm64-v8a/libkeeva_facade.so', elf, compress_type=zipfile.ZIP_DEFLATED)
            self.assertEqual(check.verify_apk_16kb_alignment(apk), (['arm64-v8a'], 1))

    def test_misaligned_pt_load_fails(self):
        for bad_align in (4096, 24576):
            with self.subTest(p_align=bad_align):
                elf = build_elf64(p_align=bad_align)
                with self.assertRaisesRegex(ValueError, 'p_align'):
                    check.verify_elf64_arm64_alignment(elf, 'lib/arm64-v8a/libbad.so')

    def test_misaligned_zip_offset_fails(self):
        elf = build_elf64(p_align=check.PAGE_SIZE_16KB)
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / 'misaligned_zip.apk'
            write_apk(apk, 'lib/arm64-v8a/libkeeva_facade.so', elf, align_zip_data=False)
            with self.assertRaisesRegex(ValueError, 'ZIP offset'):
                check.verify_apk_16kb_alignment(apk)
            stderr = io.StringIO()
            with redirect_stderr(stderr):
                self.assertEqual(check.main([str(apk)]), 1)
            self.assertIn('ZIP offset', stderr.getvalue())

    def test_rejects_bad_endianness_machine_and_phoff_bounds(self):
        with self.assertRaisesRegex(ValueError, 'EI_DATA'):
            check.verify_elf64_arm64_alignment(build_elf64(ei_data=2), 'libbe.so')
        with self.assertRaisesRegex(ValueError, '0xB7'):
            check.verify_elf64_arm64_alignment(build_elf64(e_machine=0x3E), 'libx64.so')
        with self.assertRaisesRegex(ValueError, 'out of bounds'):
            check.verify_elf64_arm64_alignment(build_elf64(e_phoff=16), 'liblow.so')
        truncated = build_elf64(e_phoff=64, p_align=check.PAGE_SIZE_16KB)[:-8]
        with self.assertRaisesRegex(ValueError, 'out of bounds'):
            check.verify_elf64_arm64_alignment(truncated, 'libtrunc.so')
        with self.assertRaisesRegex(ValueError, 'no PT_LOAD'):
            check.verify_elf64_arm64_alignment(build_elf64(p_type=2), 'libnoload.so')
        with self.assertRaisesRegex(ValueError, 'no program headers'):
            check.verify_elf64_arm64_alignment(build_elf64(e_phnum=0), 'libnoph.so')

    def test_rejects_unexpected_abi_and_empty_libs(self):
        elf = build_elf64(p_align=check.PAGE_SIZE_16KB)
        with tempfile.TemporaryDirectory() as tmp:
            bad_abi = Path(tmp) / 'bad_abi.apk'
            write_apk(bad_abi, 'lib/armeabi-v7a/libkeeva_facade.so', elf)
            with self.assertRaisesRegex(ValueError, 'Unexpected APK ABIs'):
                check.verify_apk_16kb_alignment(bad_abi)

            no_so = Path(tmp) / 'no_so.apk'
            write_apk(no_so, 'lib/arm64-v8a/readme.txt', b'not a library')
            with self.assertRaisesRegex(ValueError, 'no arm64-v8a native libraries'):
                check.verify_apk_16kb_alignment(no_so)


if __name__ == '__main__':
    unittest.main()
