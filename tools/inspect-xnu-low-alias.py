#!/usr/bin/env python3
"""Verify the x86_64 low physical aliases of a statically slid XNU kernel."""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

MAGIC_64 = 0xFEEDFACF
CPU_X86_64 = 0x01000007
LC_SEGMENT_64 = 0x19
HEADER = struct.Struct("<IiiIIIII")
LOAD = struct.Struct("<II")
SEGMENT = struct.Struct("<II16sQQQQiiII")
U64_MAX = (1 << 64) - 1


class LayoutError(ValueError):
    pass


def inspect(path: Path) -> tuple[list[tuple[str, int, int]], int, int]:
    data = path.read_bytes()
    if len(data) < HEADER.size:
        raise LayoutError("truncated Mach-O header")
    magic, cputype, _subtype, filetype, ncmds, sizeofcmds, _flags, _reserved = HEADER.unpack_from(data)
    if magic != MAGIC_64:
        raise LayoutError(f"unexpected Mach-O magic 0x{magic:08x}")
    if cputype != CPU_X86_64:
        raise LayoutError(f"wrong CPU type 0x{cputype & 0xffffffff:08x}; expected x86_64")
    if filetype != 0x2:
        raise LayoutError(f"expected raw MH_EXECUTE kernel, got filetype 0x{filetype:x}")
    if sizeofcmds > len(data) - HEADER.size:
        raise LayoutError("load-command table exceeds file")
    if ncmds > sizeofcmds // LOAD.size:
        raise LayoutError("load-command count cannot fit in command table")

    cursor = HEADER.size
    end = HEADER.size + sizeofcmds
    segments: list[tuple[str, int, int]] = []
    for index in range(ncmds):
        if cursor > end - LOAD.size:
            raise LayoutError(f"load command {index} is truncated")
        cmd, cmdsize = LOAD.unpack_from(data, cursor)
        if cmdsize < LOAD.size or cmdsize % 8 or cmdsize > end - cursor:
            raise LayoutError(f"load command {index} has invalid size {cmdsize}")
        if cmd == LC_SEGMENT_64:
            if cmdsize < SEGMENT.size:
                raise LayoutError(f"segment command {index} is undersized")
            _, _, raw_name, vmaddr, vmsize, fileoff, filesize, _, _, nsects, _ = SEGMENT.unpack_from(data, cursor)
            if vmaddr > U64_MAX - vmsize:
                raise LayoutError("segment virtual address range overflows")
            if filesize > vmsize or fileoff > len(data) or filesize > len(data) - fileoff:
                raise LayoutError("segment file or virtual range is invalid")
            if cmdsize != SEGMENT.size + nsects * 80:
                raise LayoutError("segment section count does not match command size")
            if vmsize:
                name = raw_name.split(b"\0", 1)[0].decode("ascii", errors="replace")
                segments.append((name, vmaddr, vmsize))
        cursor += cmdsize

    if cursor != end:
        raise LayoutError("load commands do not consume sizeofcmds exactly")
    if not segments:
        raise LayoutError("no non-empty 64-bit segments were found")

    low = min(vm for _, vm, _ in segments)
    high = max(vm + size for _, vm, size in segments)
    if high - low >= (1 << 32):
        raise LayoutError("kernel segment span is 4 GiB or larger")
    low32 = low & 0xFFFFFFFF
    high32_exclusive = low32 + (high - low)
    if high32_exclusive > (1 << 32):
        raise LayoutError("low 32-bit physical alias span wraps")
    return segments, low32, high32_exclusive


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path)
    parser.add_argument("--expect-low32-base", type=lambda x: int(x, 0), default=0x900000)
    parser.add_argument("--max-low32-end", type=lambda x: int(x, 0), default=0x2800000)
    args = parser.parse_args()

    try:
        segments, low32, high32 = inspect(args.kernel)
        if low32 != args.expect_low32_base:
            raise LayoutError(
                f"low 32-bit alias starts at 0x{low32:x}; expected 0x{args.expect_low32_base:x}"
            )
        if high32 > args.max_low32_end:
            raise LayoutError(
                f"low 32-bit alias ends at 0x{high32:x}; limit is 0x{args.max_low32_end:x}"
            )
    except (OSError, LayoutError) as exc:
        print(f"XNU low-alias validation FAILED: {exc}", file=sys.stderr)
        return 1

    print(f"XNU low-alias validation PASSED: {args.kernel}")
    print(f"Low 32-bit alias: [0x{low32:08x}, 0x{high32:08x})")
    for name, vmaddr, vmsize in segments:
        print(
            f"  {name:<16} low32=0x{vmaddr & 0xffffffff:08x} "
            f"vmaddr=0x{vmaddr:016x} vmsize=0x{vmsize:x}"
        )
    print("Static link-slide layout check only; this does not prove XNU is bootable.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
