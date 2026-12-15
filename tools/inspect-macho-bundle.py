#!/usr/bin/env python3
"""Validate a thin x86_64 MH_BUNDLE Mach-O input for the XNU KC builder.

This checks the actual Mach-O header rather than parsing human-oriented output
from the host's `file` utility (which varies by platform/version).
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_X86_64 = 0x01000007
MH_BUNDLE = 0x8
MH_KEXT_BUNDLE = 0xB
HEADER = struct.Struct("<IiiIIIII")
LOAD_COMMAND = struct.Struct("<II")
MAX_LOAD_COMMAND_BYTES = 16 * 1024 * 1024


class MachOError(ValueError):
    """The supplied file is not a structurally valid x86_64 MH_BUNDLE."""


def inspect(path: Path) -> dict[str, int]:
    data = path.read_bytes()
    if len(data) < HEADER.size:
        raise MachOError("file is smaller than a 64-bit Mach-O header")

    magic, cputype, _cpusubtype, filetype, ncmds, sizeofcmds, _flags, _reserved = (
        HEADER.unpack_from(data)
    )
    if magic != MH_MAGIC_64:
        raise MachOError(f"expected little-endian MH_MAGIC_64, got 0x{magic:08x}")
    if (cputype & 0xFFFFFFFF) != CPU_TYPE_X86_64:
        raise MachOError(
            f"wrong CPU type 0x{cputype & 0xffffffff:08x}; expected x86_64"
        )
    if filetype == MH_KEXT_BUNDLE:
        raise MachOError(
            "file type is MH_KEXT_BUNDLE; the pinned x86_64 kc-builder "
            "requires relocatable MH_BUNDLE input"
        )
    if filetype != MH_BUNDLE:
        raise MachOError(
            f"wrong Mach-O file type 0x{filetype:08x}; expected MH_BUNDLE (0x8)"
        )
    if ncmds == 0:
        raise MachOError("bundle has no load commands")
    if sizeofcmds > MAX_LOAD_COMMAND_BYTES:
        raise MachOError("load-command table exceeds the configured safety limit")
    if ncmds > sizeofcmds // LOAD_COMMAND.size:
        raise MachOError("load-command count cannot fit in the declared table")
    if sizeofcmds > len(data) - HEADER.size:
        raise MachOError("load-command table extends beyond end of file")

    cursor = HEADER.size
    commands_end = HEADER.size + sizeofcmds
    for index in range(ncmds):
        if cursor > commands_end - LOAD_COMMAND.size:
            raise MachOError(f"load command {index} header is truncated")
        _command, command_size = LOAD_COMMAND.unpack_from(data, cursor)
        if command_size < LOAD_COMMAND.size or command_size % 8:
            raise MachOError(
                f"load command {index} has invalid size {command_size}"
            )
        if command_size > commands_end - cursor:
            raise MachOError(
                f"load command {index} extends beyond the command table"
            )
        cursor += command_size

    if cursor != commands_end:
        raise MachOError("load-command sizes do not exactly consume sizeofcmds")

    return {
        "size": len(data),
        "cputype": cputype & 0xFFFFFFFF,
        "filetype": filetype,
        "ncmds": ncmds,
        "sizeofcmds": sizeofcmds,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path, help="path to the KEXT executable")
    args = parser.parse_args()

    try:
        result = inspect(args.bundle)
    except (OSError, MachOError) as exc:
        print(f"Mach-O bundle validation FAILED: {exc}", file=sys.stderr)
        return 1

    print(f"Mach-O bundle validation PASSED: {args.bundle}")
    print("Architecture: x86_64; file type: MH_BUNDLE (0x8)")
    print(
        f"Size: {result['size']} bytes; load commands: {result['ncmds']}; "
        f"command bytes: {result['sizeofcmds']}"
    )
    print("This validates the bundle header only; it does not prove KPI or KC compatibility.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
