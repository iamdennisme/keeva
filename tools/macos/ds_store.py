"""Minimal headless Finder .DS_Store (Bud1) and Alias v2 writer/parser for DMGs."""
from __future__ import annotations

import os
from pathlib import Path
import plistlib
import struct

from installer.spec import InstallerSpec

MAC_EPOCH_OFFSET = 2_082_844_800
DS_STORE_MAGIC = b'Bud1'
PAGE_SIZE = 4096


def _encode_alias_record(
    *,
    volume_name: str,
    volume_created_unix: float,
    parent_cnid: int,
    target_cnid: int,
    parent_name: str,
    target_name: str,
    posix_rel_path: str,
) -> bytes:
    """Build a Mac OS Alias Record v2 targeting a file inside the mounted DMG."""
    vol_name_mac = volume_name.encode('mac_roman', errors='replace')[:27]
    target_mac = target_name.encode('mac_roman', errors='replace')[:63]
    parent_mac = parent_name.encode('mac_roman', errors='replace')[:63]
    mac_time = max(0, int(volume_created_unix + MAC_EPOCH_OFFSET))

    header = bytearray(150)
    struct.pack_into('>I', header, 0, 0)  # userType
    struct.pack_into('>H', header, 4, 0)  # total size placeholder
    struct.pack_into('>H', header, 6, 2)  # version 2
    struct.pack_into('>H', header, 8, 0)  # kind: file
    header[10] = len(vol_name_mac)
    header[11:11 + len(vol_name_mac)] = vol_name_mac
    struct.pack_into('>I', header, 38, mac_time)
    header[42:44] = b'H+'
    struct.pack_into('>H', header, 44, 0)  # fixed volume
    struct.pack_into('>I', header, 46, parent_cnid & 0xFFFFFFFF)
    header[50] = len(target_mac)
    header[51:51 + len(target_mac)] = target_mac
    struct.pack_into('>I', header, 114, target_cnid & 0xFFFFFFFF)
    struct.pack_into('>I', header, 118, 0)  # creation date
    header[122:126] = b'\x00\x00\x00\x00'  # file type
    header[126:130] = b'\x00\x00\x00\x00'  # file creator
    struct.pack_into('>h', header, 130, -1)  # nlvlFrom
    struct.pack_into('>h', header, 132, -1)  # nlvlTo
    struct.pack_into('>I', header, 134, 0x00000D02)  # volume attrs
    struct.pack_into('>H', header, 138, 0)  # vol fsId

    extras = bytearray()

    def add_extra(tag: int, payload: bytes) -> None:
        extras.extend(struct.pack('>hH', tag, len(payload)))
        extras.extend(payload)
        if len(payload) % 2:
            extras.append(0)

    add_extra(0, parent_mac)  # parent directory name
    target_u16 = target_name.encode('utf-16be')
    add_extra(14, struct.pack('>H', len(target_name)) + target_u16)
    vol_u16 = volume_name.encode('utf-16be')
    add_extra(15, struct.pack('>H', len(volume_name)) + vol_u16)
    add_extra(18, posix_rel_path.encode('utf-8'))  # volume-relative POSIX path
    add_extra(19, f'/Volumes/{volume_name}'.encode('utf-8'))  # volume mount path
    extras.extend(struct.pack('>hH', -1, 0))  # terminator

    record = bytes(header) + bytes(extras)
    result = bytearray(record)
    struct.pack_into('>H', result, 4, len(result))
    return bytes(result)


def _encode_entry(filename: str, fourcc: str, data_type: str, value: object) -> bytes:
    name_u16 = filename.encode('utf-16be')
    out = bytearray()
    out.extend(struct.pack('>I', len(filename)))
    out.extend(name_u16)
    out.extend(fourcc.encode('ascii'))
    out.extend(data_type.encode('ascii'))
    if data_type == 'long':
        out.extend(struct.pack('>I', int(value)))
    elif data_type == 'shor':
        out.extend(struct.pack('>I', int(value) & 0xFFFF))
    elif data_type == 'bool':
        out.extend(b'\x01' if value else b'\x00')
    elif data_type == 'blob':
        blob = bytes(value)
        out.extend(struct.pack('>I', len(blob)))
        out.extend(blob)
    elif data_type == 'type':
        out.extend(bytes(value).ljust(4, b' ')[:4])
    elif data_type == 'ustr':
        text_u16 = str(value).encode('utf-16be')
        out.extend(struct.pack('>I', len(str(value))))
        out.extend(text_u16)
    else:
        raise ValueError(f'Unsupported DS_Store entry type: {data_type}')
    return bytes(out)


def _decode_entry(buf: bytes, pos: int) -> tuple[str, str, str, object, int]:
    name_len = struct.unpack_from('>I', buf, pos)[0]
    pos += 4
    filename = buf[pos:pos + name_len * 2].decode('utf-16be')
    pos += name_len * 2
    fourcc = buf[pos:pos + 4].decode('ascii')
    pos += 4
    data_type = buf[pos:pos + 4].decode('ascii')
    pos += 4
    if data_type == 'long':
        value: object = struct.unpack_from('>I', buf, pos)[0]
        pos += 4
    elif data_type == 'shor':
        value = struct.unpack_from('>I', buf, pos)[0]
        pos += 4
    elif data_type == 'bool':
        value = buf[pos] != 0
        pos += 1
    elif data_type == 'blob':
        blob_len = struct.unpack_from('>I', buf, pos)[0]
        pos += 4
        value = buf[pos:pos + blob_len]
        pos += blob_len
    elif data_type == 'type':
        value = buf[pos:pos + 4]
        pos += 4
    elif data_type == 'ustr':
        text_len = struct.unpack_from('>I', buf, pos)[0]
        pos += 4
        value = buf[pos:pos + text_len * 2].decode('utf-16be')
        pos += text_len * 2
    else:
        raise ValueError(f'Unsupported DS_Store entry type: {data_type}')
    return filename, fourcc, data_type, value, pos


def _block_addr(offset: int, order: int) -> int:
    if offset % (1 << order) != 0:
        raise ValueError(f'Unaligned buddy block offset 0x{offset:x} for order {order}')
    return (offset & ~0x1F) | (order & 0x1F)


def build_ds_store(entries: list[tuple[str, str, str, object]]) -> bytes:
    """Write a deterministic single-leaf or multi-leaf Bud1 .DS_Store."""
    sorted_entries = sorted(entries, key=lambda item: (item[0].lower(), item[1]))
    encoded = [_encode_entry(name, fourcc, dtype, val) for name, fourcc, dtype, val in sorted_entries]

    # Pack into leaf pages of <= PAGE_SIZE - 8 bytes.
    max_leaf = PAGE_SIZE - 8
    leaf_pages: list[bytes] = []
    current_items: list[bytes] = []
    current_len = 8
    for blob in encoded:
        if current_items and current_len + len(blob) > max_leaf:
            page = struct.pack('>II', 0, len(current_items)) + b''.join(current_items)
            leaf_pages.append(page.ljust(PAGE_SIZE, b'\x00'))
            current_items = []
            current_len = 8
        current_items.append(blob)
        current_len += len(blob)
    if len(encoded) > 0 and current_len > PAGE_SIZE:
        raise ValueError('Single DS_Store entry exceeds page size')
    last_page = struct.pack('>II', 0, len(current_items)) + b''.join(current_items)
    leaf_pages.append(last_page.ljust(PAGE_SIZE, b'\x00'))

    if len(leaf_pages) == 1:
        root_block_id = 2
        levels = 0
        blocks: list[tuple[int, int, bytes]] = []
        # Block 1: DSDB header (20B -> order 5 = 32B)
        dsdb = struct.pack('>IIIII', root_block_id, levels, len(sorted_entries), 1, PAGE_SIZE)
        blocks.append((0x20, 5, dsdb.ljust(32, b'\x00')))
        # Block 2: leaf page (4096B -> order 12)
        blocks.append((0x1000, 12, leaf_pages[0]))
        root_offset = 0x2000
    else:
        # Multi-leaf fallback: single internal root pointing to leaf blocks.
        if len(leaf_pages) > 128:
            raise ValueError('Too many DS_Store entries')
        blocks = []
        # Block 1: DSDB header
        root_block_id = 2
        levels = 1
        dsdb = struct.pack('>IIIII', root_block_id, levels, len(sorted_entries), len(leaf_pages) + 1, PAGE_SIZE)
        blocks.append((0x20, 5, dsdb.ljust(32, b'\x00')))
        # Build internal root pointing to leaf blocks 3..N+2
        # Re-split using raw sorted_entries so we retain separator records cleanly.
        groups: list[list[tuple[str, str, str, object]]] = []
        cur_group: list[tuple[str, str, str, object]] = []
        cur_len = 8
        for item, blob in zip(sorted_entries, encoded):
            if cur_group and cur_len + len(blob) > max_leaf:
                groups.append(cur_group)
                cur_group = []
                cur_len = 8
            cur_group.append(item)
            cur_len += len(blob)
        if cur_group:
            groups.append(cur_group)
        root_buf = bytearray()
        separators: list[tuple[str, str, str, object]] = []
        leaf_blobs: list[bytes] = []
        for idx, grp in enumerate(groups):
            if idx < len(groups) - 1:
                separators.append(grp.pop())
            grp_encoded = [_encode_entry(*e) for e in grp]
            page = struct.pack('>II', 0, len(grp_encoded)) + b''.join(grp_encoded)
            leaf_blobs.append(page.ljust(PAGE_SIZE, b'\x00'))
        root_buf.extend(struct.pack('>II', 3 + len(leaf_blobs) - 1, len(separators)))
        for idx, sep in enumerate(separators):
            root_buf.extend(struct.pack('>I', 3 + idx))
            root_buf.extend(_encode_entry(*sep))
        root_page = bytes(root_buf).ljust(PAGE_SIZE, b'\x00')
        if len(root_buf) > PAGE_SIZE:
            raise ValueError('DS_Store root node overflow')
        blocks.append((0x1000, 12, root_page))
        for idx, page in enumerate(leaf_blobs):
            blocks.append((0x2000 + idx * PAGE_SIZE, 12, page))
        root_offset = ((0x2000 + len(leaf_blobs) * PAGE_SIZE) + 0x7FF) & ~0x7FF

    # Block 0 is root allocator table.
    block_count = 1 + len(blocks)
    root_table = bytearray()
    root_table.extend(struct.pack('>II', block_count, 0))
    root_order = 11  # 2048 bytes
    root_size = 1 << root_order
    # Ensure root_offset aligns to root_order.
    align_mask = root_size - 1
    root_offset = (root_offset + align_mask) & ~align_mask
    root_table.extend(struct.pack('>I', _block_addr(root_offset, root_order)))
    for off, order, _ in blocks:
        root_table.extend(struct.pack('>I', _block_addr(off, order)))
    # Pad block directory to 256 entries.
    root_table.extend(b'\x00' * (4 * (256 - block_count)))
    # Directory: 1 entry ("DSDB" -> block 1)
    root_table.extend(struct.pack('>I', 1))
    root_table.extend(b'\x04DSDB')
    root_table.extend(struct.pack('>I', 1))
    # 32 empty free lists.
    root_table.extend(struct.pack('>I', 0) * 32)
    if len(root_table) > root_size:
        raise ValueError('DS_Store allocator table overflow')
    root_table_bytes = bytes(root_table).ljust(root_size, b'\x00')

    total_len = 4 + root_offset + root_size
    image = bytearray(total_len)
    struct.pack_into('>I', image, 0, 1)
    image[4:8] = DS_STORE_MAGIC
    struct.pack_into('>III', image, 8, root_offset, root_size, root_offset)
    for off, _, payload in blocks:
        image[4 + off:4 + off + len(payload)] = payload
    image[4 + root_offset:4 + root_offset + root_size] = root_table_bytes
    return bytes(image)


def parse_ds_store(data: bytes) -> dict[tuple[str, str], tuple[str, object]]:
    """Parse a Bud1 .DS_Store written by build_ds_store for verification."""
    if len(data) < 36 or data[0:4] != b'\x00\x00\x00\x01' or data[4:8] != DS_STORE_MAGIC:
        raise ValueError('Invalid .DS_Store header')
    root_offset, root_size, root_offset_copy = struct.unpack_from('>III', data, 8)
    if root_offset != root_offset_copy or 4 + root_offset + root_size > len(data):
        raise ValueError('Corrupt .DS_Store root pointer')
    alloc_base = 4 + root_offset
    block_count = struct.unpack_from('>I', data, alloc_base)[0]
    addrs = [struct.unpack_from('>I', data, alloc_base + 8 + i * 4)[0] for i in range(block_count)]

    def block_bytes(block_id: int) -> bytes:
        addr = addrs[block_id]
        order = addr & 0x1F
        off = addr & ~0x1F
        size = 1 << order
        return data[4 + off:4 + off + size]

    dir_pos = alloc_base + 8 + 256 * 4
    dir_count = struct.unpack_from('>I', data, dir_pos)[0]
    dir_pos += 4
    directory: dict[str, int] = {}
    for _ in range(dir_count):
        name_len = data[dir_pos]
        dir_pos += 1
        name = data[dir_pos:dir_pos + name_len].decode('ascii')
        dir_pos += name_len
        block_id = struct.unpack_from('>I', data, dir_pos)[0]
        dir_pos += 4
        directory[name] = block_id
    dsdb_id = directory.get('DSDB')
    if dsdb_id is None:
        raise ValueError('Missing DSDB root in .DS_Store')
    root_node_id, _levels, _num_records, _num_nodes, _page_size = struct.unpack_from('>IIIII', block_bytes(dsdb_id), 0)

    result: dict[tuple[str, str], tuple[str, object]] = {}

    def walk(node_id: int) -> None:
        node = block_bytes(node_id)
        next_child, count = struct.unpack_from('>II', node, 0)
        pos = 8
        for _ in range(count):
            if next_child != 0:
                child_id = struct.unpack_from('>I', node, pos)[0]
                pos += 4
                walk(child_id)
            filename, fourcc, dtype, value, pos = _decode_entry(node, pos)
            result[(filename, fourcc)] = (dtype, value)
        if next_child != 0:
            walk(next_child)

    walk(root_node_id)
    return result


def write_dmg_ds_store(
    mount: Path,
    spec: InstallerSpec,
    *,
    background_rel: str = '.background/background.tiff',
    window_origin: tuple[int, int] = (240, 180),
) -> Path:
    """Write a complete Finder icon-view .DS_Store into a mounted RW DMG volume."""
    bg_path = mount / background_rel
    bg_stat = os.stat(bg_path)
    parent_stat = os.stat(bg_path.parent)
    mount_stat = os.stat(mount)
    vol_created = getattr(mount_stat, 'st_birthtime', mount_stat.st_mtime)

    alias = _encode_alias_record(
        volume_name=spec.app_name,
        volume_created_unix=vol_created,
        parent_cnid=parent_stat.st_ino,
        target_cnid=bg_stat.st_ino,
        parent_name=bg_path.parent.name,
        target_name=bg_path.name,
        posix_rel_path=background_rel,
    )
    wx, wy = window_origin
    bwsp = plistlib.dumps(
        {
            'ContainerShowSidebar': False,
            'ShowPathbar': False,
            'ShowSidebar': False,
            'ShowStatusBar': False,
            'ShowTabView': False,
            'ShowToolbar': False,
            'WindowBounds': f'{{{{{wx}, {wy}}}, {{{spec.macos.dmg_window_width}, {spec.macos.dmg_window_height}}}}}',
        },
        fmt=plistlib.FMT_BINARY,
    )
    icvp = plistlib.dumps(
        {
            'arrangeBy': 'none',
            'backgroundColorBlue': 1.0,
            'backgroundColorGreen': 1.0,
            'backgroundColorRed': 1.0,
            'backgroundImageAlias': alias,
            'backgroundType': 2,
            'gridOffsetX': 0.0,
            'gridOffsetY': 0.0,
            'gridSpacing': 100.0,
            'iconSize': float(spec.macos.dmg_icon_size),
            'labelOnBottom': True,
            'showIconPreview': True,
            'showItemInfo': False,
            'textSize': 13.0,
            'viewOptionsVersion': 1,
        },
        fmt=plistlib.FMT_BINARY,
    )
    entries: list[tuple[str, str, str, object]] = [
        ('.', 'bwsp', 'blob', bwsp),
        ('.', 'icvp', 'blob', icvp),
        ('.', 'vSrn', 'long', 1),
        (f'{spec.app_name}.app', 'Iloc', 'blob', struct.pack('>II8x', spec.macos.dmg_app_x, spec.macos.dmg_app_y)),
        ('Applications', 'Iloc', 'blob', struct.pack('>II8x', spec.macos.dmg_apps_x, spec.macos.dmg_apps_y)),
    ]
    destination = mount / '.DS_Store'
    destination.write_bytes(build_ds_store(entries))
    return destination
