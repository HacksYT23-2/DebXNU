#!/usr/bin/env python3
"""Validate and summarize a little-endian x86_64 Mach-O kernel image.

This is an offline inspection tool. It does not load, relocate, or execute XNU.
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_X86_64 = 0x01000007
MH_EXECUTE = 0x2
LC_SEGMENT_64 = 0x19
LC_UNIXTHREAD = 0x5
X86_THREAD_STATE64 = 4
X86_THREAD_STATE64_COUNT = 42
X86_THREAD_STATE64_RIP_INDEX = 16
HEADER = struct.Struct("<IiiIIIII")
LOAD_COMMAND = struct.Struct("<II")
SEGMENT_64 = struct.Struct("<II16sQQQQiiII")
SECTION_64_SIZE = 80
MAX_COMMAND_BYTES = 1024 * 1024
U64_MAX = (1 << 64) - 1


class MachOError(ValueError):
    pass


def inspect(path: Path) -> tuple[list[dict[str, int | str]], int]:
    data = path.read_bytes()
    if len(data) < HEADER.size:
        raise MachOError("file is smaller than a 64-bit Mach-O header")

    magic, cputype, _cpusubtype, filetype, ncmds, sizeofcmds, _flags, _reserved = HEADER.unpack_from(data)
    if magic != MH_MAGIC_64:
        raise MachOError(f"unexpected Mach-O magic 0x{magic:08x}")
    if cputype != CPU_TYPE_X86_64:
        raise MachOError(f"wrong CPU type 0x{cputype & 0xffffffff:08x}; expected x86_64")
    if filetype != MH_EXECUTE:
        raise MachOError(f"wrong file type 0x{filetype:08x}; expected MH_EXECUTE")
    if not ncmds:
        raise MachOError("Mach-O header has no load commands")
    if sizeofcmds > MAX_COMMAND_BYTES:
        raise MachOError(f"load-command table exceeds {MAX_COMMAND_BYTES} bytes")
    if ncmds > sizeofcmds // LOAD_COMMAND.size:
        raise MachOError("load-command count cannot fit in the declared command table")
    if sizeofcmds > len(data) - HEADER.size:
        raise MachOError("load-command table extends beyond end of file")

    cursor = HEADER.size
    end = HEADER.size + sizeofcmds
    segments: list[dict[str, int | str]] = []
    entry_rip: int | None = None

    for index in range(ncmds):
        if cursor > end - LOAD_COMMAND.size:
            raise MachOError(f"load command {index} header is truncated")
        cmd, cmdsize = LOAD_COMMAND.unpack_from(data, cursor)
        if cmdsize < LOAD_COMMAND.size or cmdsize % 8:
            raise MachOError(f"load command {index} has invalid size {cmdsize}")
        if cmdsize > end - cursor:
            raise MachOError(f"load command {index} extends beyond the command table")

        if cmd == LC_SEGMENT_64:
            if cmdsize < SEGMENT_64.size:
                raise MachOError(f"segment command {index} is shorter than LC_SEGMENT_64")
            (_, _, raw_name, vmaddr, vmsize, fileoff, filesize,
             _maxprot, _initprot, nsects, _segflags) = SEGMENT_64.unpack_from(data, cursor)
            name = raw_name.split(b"\0", 1)[0].decode("ascii", errors="replace")
            section_capacity = (cmdsize - SEGMENT_64.size) // SECTION_64_SIZE
            section_bytes = cmdsize - SEGMENT_64.size
            if section_bytes % SECTION_64_SIZE or nsects != section_capacity:
                raise MachOError(f"segment {name!r} section count/command size is inconsistent")
            if filesize > vmsize:
                raise MachOError(f"segment {name!r} file size exceeds its virtual size")
            if vmsize > U64_MAX - vmaddr:
                raise MachOError(f"segment {name!r} virtual address range overflows 64 bits")
            if fileoff > len(data) or filesize > len(data) - fileoff:
                raise MachOError(f"segment {name!r} file range extends beyond end of file")
            if filesize:
                segments.append({
                    "name": name,
                    "vmaddr": vmaddr,
                    "vmsize": vmsize,
                    "fileoff": fileoff,
                    "filesize": filesize,
                    "sections": nsects,
                })

        elif cmd == LC_UNIXTHREAD:
            state_cursor = cursor + LOAD_COMMAND.size
            command_end = cursor + cmdsize
            if command_end - state_cursor < 8:
                raise MachOError(f"LC_UNIXTHREAD command {index} is missing its state header")
            while state_cursor <= command_end - 8:
                flavor, count = struct.unpack_from("<II", data, state_cursor)
                state_cursor += 8
                state_bytes = count * 4
                if state_bytes > command_end - state_cursor:
                    raise MachOError(f"LC_UNIXTHREAD command {index} state exceeds its command")
                if flavor == X86_THREAD_STATE64:
                    if count < X86_THREAD_STATE64_COUNT or entry_rip is not None:
                        raise MachOError("LC_UNIXTHREAD has an undersized or duplicate x86_64 thread state")
                    entry_rip = struct.unpack_from(
                        "<Q", data,
                        state_cursor + X86_THREAD_STATE64_RIP_INDEX * 8
                    )[0]
                state_cursor += state_bytes
            if state_cursor != command_end:
                raise MachOError(f"LC_UNIXTHREAD command {index} has trailing or malformed state data")

        cursor += cmdsize

    if cursor != end:
        raise MachOError("load-command sizes do not exactly consume sizeofcmds")
    if not segments:
        raise MachOError("no file-backed LC_SEGMENT_64 commands were found")
    if entry_rip is None or entry_rip == 0:
        raise MachOError("no valid x86_64 LC_UNIXTHREAD entry point was found")
    if not any(
        entry_rip >= int(segment["vmaddr"])
        and entry_rip - int(segment["vmaddr"]) < int(segment["filesize"])
        for segment in segments
    ):
        raise MachOError(f"entry point 0x{entry_rip:016x} is outside all file-backed segments")

    return segments, entry_rip


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path, help="path to kernel.development")
    args = parser.parse_args()
    try:
        segments, entry_rip = inspect(args.kernel)
    except (OSError, MachOError) as exc:
        print(f"Mach-O validation FAILED: {exc}", file=sys.stderr)
        return 1

    total = sum(int(segment["filesize"]) for segment in segments)
    print(f"Mach-O validation PASSED: {args.kernel}")
    print(f"Architecture: x86_64; file-backed segments: {len(segments)}; bytes: {total}")
    print(f"LC_UNIXTHREAD entry point: 0x{entry_rip:016x}")
    for segment in segments:
        print(
            f"  {segment['name']:<16} "
            f"vmaddr=0x{int(segment['vmaddr']):016x} "
            f"vmsize=0x{int(segment['vmsize']):x} "
            f"fileoff=0x{int(segment['fileoff']):x} "
            f"filesize=0x{int(segment['filesize']):x} "
            f"sections={segment['sections']}"
        )
    print("Note: validation only; this does not prove the image is bootable.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
