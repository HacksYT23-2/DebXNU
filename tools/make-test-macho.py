#!/usr/bin/env python3
"""Create a tiny valid x86_64 Mach-O header/segment fixture for QEMU tests."""

import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_X86_64 = 0x01000007
MH_EXECUTE = 0x2
LC_SEGMENT_64 = 0x19

header_size = 32
segment_size = 72
file_size = header_size + segment_size
header = struct.pack(
    "<IiiIIIII",
    MH_MAGIC_64,
    CPU_TYPE_X86_64,
    3,
    MH_EXECUTE,
    1,
    segment_size,
    0,
    0,
)
segment = struct.pack(
    "<II16sQQQQiiII",
    LC_SEGMENT_64,
    segment_size,
    b"__TEXT",
    0x100000,
    0x1000,
    0,
    file_size,
    7,
    5,
    0,
    0,
)

destination = Path(sys.argv[1])
fixture_mode = sys.argv[2] if len(sys.argv) > 2 else "valid"
destination.parent.mkdir(parents=True, exist_ok=True)
if fixture_mode == "--invalid-arch":
    header = struct.pack(
        "<IiiIIIII",
        MH_MAGIC_64,
        0x0100000C,  # ARM64: deliberately wrong for this x86_64 target.
        0,
        MH_EXECUTE,
        1,
        segment_size,
        0,
        0,
    )
elif fixture_mode == "--invalid-segment":
    segment = struct.pack(
        "<II16sQQQQiiII",
        LC_SEGMENT_64,
        segment_size,
        b"__TEXT",
        0x100000,
        0x1000,
        0,
        file_size + 1,
        7,
        5,
        0,
        0,
    )
destination.write_bytes(header + segment)
