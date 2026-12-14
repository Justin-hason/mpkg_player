#!/usr/bin/env python3
"""PKGM0014 封包工具：打包 / 解包 / 列表。

用法：
    python tools/make_mpkg.py pack   out.mpkg  wallpaper.mp4 project.json preview.gif
    python tools/make_mpkg.py list   sample.mpkg
    python tools/make_mpkg.py unpack sample.mpkg out_dir

布局（与 lib/core/mpkg/mpkg_format.dart 保持一致）：
    offset 0   : 08 00 00 00      版本/填充
    offset 4   : "PKGM0014"       签名
    offset 12  : file_count       uint32 LE
    entries    : name_len uint32 | name utf8 | offset uint32 | size uint32
    data       : 紧跟目录，按 offset 连续存放（offset 相对数据区起点）
"""

from __future__ import annotations

import os
import struct
import sys
from pathlib import Path

SIGNATURE = b"PKGM0014"
HEADER = struct.pack("<I", 8) + SIGNATURE


def pack(out_path: Path, files: list[Path]) -> None:
    table = bytearray()
    data = bytearray()
    offset = 0
    for path in files:
        name = path.name.encode("utf-8")
        payload = path.read_bytes()
        table += struct.pack("<I", len(name)) + name
        table += struct.pack("<II", offset, len(payload))
        data += payload
        offset += len(payload)
    blob = HEADER + struct.pack("<I", len(files)) + bytes(table) + bytes(data)
    out_path.write_bytes(blob)
    print(f"packed {out_path} ({len(blob)} bytes, {len(files)} entries)")


def read_directory(blob: bytes) -> tuple[int, list[tuple[str, int, int]]]:
    if blob[4:12] != SIGNATURE:
        raise SystemExit("not a PKGM0014 package")
    (count,) = struct.unpack_from("<I", blob, 12)
    pos = 16
    entries: list[tuple[str, int, int]] = []
    for _ in range(count):
        (name_len,) = struct.unpack_from("<I", blob, pos)
        pos += 4
        name = blob[pos : pos + name_len].decode("utf-8", "replace")
        pos += name_len
        off, size = struct.unpack_from("<II", blob, pos)
        pos += 8
        entries.append((name, off, size))
    return pos, entries


def list_entries(path: Path) -> None:
    blob = path.read_bytes()
    data_offset, entries = read_directory(blob)
    print(f"{path}  data_offset={data_offset}  entries={len(entries)}")
    for name, off, size in entries:
        print(f"  {size:>12,}  {name}")


def unpack(path: Path, out_dir: Path) -> None:
    blob = path.read_bytes()
    data_offset, entries = read_directory(blob)
    out_dir.mkdir(parents=True, exist_ok=True)
    for name, off, size in entries:
        safe = Path(name.replace("\\", "/")).name or "unnamed"
        target = out_dir / safe
        target.write_bytes(blob[data_offset + off : data_offset + off + size])
        print(f"  -> {target} ({size} bytes)")


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__)
        return 2
    cmd = argv[1]
    if cmd == "pack":
        out = Path(argv[2])
        files = [Path(a) for a in argv[3:]]
        missing = [str(f) for f in files if not f.is_file()]
        if not files or missing:
            print(f"missing input files: {missing}")
            return 2
        pack(out, files)
        return 0
    if cmd == "list":
        list_entries(Path(argv[2]))
        return 0
    if cmd == "unpack":
        unpack(Path(argv[2]), Path(argv[3]))
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
