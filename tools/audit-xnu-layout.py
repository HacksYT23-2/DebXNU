#!/usr/bin/env python3
"""Audit candidate low-32-bit XNU segment aliases without loading the image.

The alias calculation is an observation about a particular Mach-O artifact,
not a statement that these addresses are safe or correct physical destinations.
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
U32_SPACE = 1 << 32
U64_MAX = (1 << 64) - 1


class LayoutError(ValueError):
    """The Mach-O is malformed or its candidate low-memory layout is unsafe."""


def inspect_layout(path: Path) -> dict:
    data = path.read_bytes()
    if len(data) < HEADER.size:
        raise LayoutError("file is smaller than a 64-bit Mach-O header")

    magic, cputype, _subtype, filetype, ncmds, sizeofcmds, _flags, _reserved = (
        HEADER.unpack_from(data)
    )
    if magic != MH_MAGIC_64:
        raise LayoutError(f"unexpected Mach-O magic 0x{magic:08x}")
    if (cputype & 0xFFFFFFFF) != CPU_TYPE_X86_64:
        raise LayoutError(f"wrong CPU type 0x{cputype & 0xffffffff:08x}; expected x86_64")
    if filetype != MH_EXECUTE:
        raise LayoutError(f"wrong file type 0x{filetype:08x}; expected MH_EXECUTE")
    if ncmds == 0 or sizeofcmds > MAX_COMMAND_BYTES:
        raise LayoutError("empty or excessively large load-command table")
    if ncmds > sizeofcmds // LOAD_COMMAND.size:
        raise LayoutError("load-command count cannot fit in the declared table")
    if sizeofcmds > len(data) - HEADER.size:
        raise LayoutError("load-command table extends beyond end of file")

    cursor = HEADER.size
    commands_end = HEADER.size + sizeofcmds
    segments: list[dict] = []
    entry_rip: int | None = None

    for index in range(ncmds):
        if cursor > commands_end - LOAD_COMMAND.size:
            raise LayoutError(f"load command {index} header is truncated")
        command, command_size = LOAD_COMMAND.unpack_from(data, cursor)
        if command_size < LOAD_COMMAND.size or command_size % 8:
            raise LayoutError(f"load command {index} has invalid size {command_size}")
        if command_size > commands_end - cursor:
            raise LayoutError(f"load command {index} exceeds sizeofcmds")

        if command == LC_SEGMENT_64:
            if command_size < SEGMENT_64.size:
                raise LayoutError(f"segment command {index} is too short")
            (_, _, raw_name, vmaddr, vmsize, fileoff, filesize,
             _maxprot, _initprot, nsects, _segflags) = SEGMENT_64.unpack_from(data, cursor)
            name = raw_name.split(b"\0", 1)[0].decode("ascii", errors="replace")
            section_bytes = command_size - SEGMENT_64.size
            if section_bytes % SECTION_64_SIZE or nsects != section_bytes // SECTION_64_SIZE:
                raise LayoutError(f"segment {name!r} has inconsistent section metadata")
            if filesize > vmsize:
                raise LayoutError(f"segment {name!r} filesize exceeds vmsize")
            if vmaddr > U64_MAX or vmsize > U64_MAX - vmaddr:
                raise LayoutError(f"segment {name!r} virtual range overflows 64 bits")
            if fileoff > len(data) or filesize > len(data) - fileoff:
                raise LayoutError(f"segment {name!r} file range exceeds the artifact")
            if vmsize:
                low_base = vmaddr & 0xFFFFFFFF
                if vmsize > U32_SPACE - low_base:
                    raise LayoutError(
                        f"segment {name!r} candidate low-32-bit range crosses 4-GiB boundary "
                        f"(0x{low_base:08x} + 0x{vmsize:x})"
                    )
                segments.append({
                    "name": name,
                    "vmaddr": vmaddr,
                    "vmsize": vmsize,
                    "fileoff": fileoff,
                    "filesize": filesize,
                    "low_base": low_base,
                    "low_end": low_base + vmsize,
                })

        elif command == LC_UNIXTHREAD:
            state_cursor = cursor + LOAD_COMMAND.size
            command_end = cursor + command_size
            if command_end - state_cursor < 8:
                raise LayoutError(f"LC_UNIXTHREAD command {index} has no thread-state header")
            while state_cursor <= command_end - 8:
                flavor, count = struct.unpack_from("<II", data, state_cursor)
                state_cursor += 8
                state_bytes = count * 4
                if state_bytes > command_end - state_cursor:
                    raise LayoutError(f"LC_UNIXTHREAD command {index} state is truncated")
                if flavor == X86_THREAD_STATE64:
                    if count < X86_THREAD_STATE64_COUNT or entry_rip is not None:
                        raise LayoutError("x86_64 thread state is undersized or duplicated")
                    entry_rip = struct.unpack_from(
                        "<Q", data,
                        state_cursor + X86_THREAD_STATE64_RIP_INDEX * 8
                    )[0]
                state_cursor += state_bytes
            if state_cursor != command_end:
                raise LayoutError(f"LC_UNIXTHREAD command {index} has trailing state bytes")

        cursor += command_size

    if cursor != commands_end:
        raise LayoutError("load-command sizes do not exactly consume sizeofcmds")
    if not segments:
        raise LayoutError("no non-empty LC_SEGMENT_64 memory ranges were found")
    if entry_rip is None or entry_rip == 0:
        raise LayoutError("no valid x86_64 LC_UNIXTHREAD entry point was found")

    entry_segment = next(
        (
            segment for segment in segments
            if entry_rip >= segment["vmaddr"]
            and entry_rip - segment["vmaddr"] < segment["filesize"]
        ),
        None,
    )
    if entry_segment is None:
        raise LayoutError(
            f"entry RIP 0x{entry_rip:016x} is not inside a file-backed segment"
        )

    ordered = sorted(segments, key=lambda segment: segment["low_base"])
    previous = None
    for segment in ordered:
        if previous is not None and segment["low_base"] < previous["low_end"]:
            raise LayoutError(
                "candidate low-32-bit segment overlap: "
                f"{previous['name']} ends at 0x{previous['low_end']:08x}, "
                f"{segment['name']} starts at 0x{segment['low_base']:08x}"
            )
        previous = segment

    return {
        "path": path,
        "segments": ordered,
        "entry_rip": entry_rip,
        "entry_low": entry_segment["low_base"] + (entry_rip - entry_segment["vmaddr"]),
        "span_start": ordered[0]["low_base"],
        "span_end": max(segment["low_end"] for segment in ordered),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path, help="path to kernel.development")
    args = parser.parse_args()
    try:
        report = inspect_layout(args.kernel)
    except (OSError, LayoutError) as exc:
        print(f"XNU layout audit FAILED: {exc}", file=sys.stderr)
        return 1

    print(f"XNU candidate low-memory layout audit PASSED: {report['path']}")
    print(f"LC_UNIXTHREAD RIP: 0x{report['entry_rip']:016x}")
    print(f"Candidate low-32-bit entry alias: 0x{report['entry_low']:08x}")
    print(
        f"Candidate span: 0x{report['span_start']:08x}–"
        f"0x{report['span_end']:08x} "
        f"({report['span_end'] - report['span_start']:,} bytes)"
    )
    print("Segments (candidate aliases; not validated physical load addresses):")
    for segment in report["segments"]:
        print(
            f"  {segment['name']:<16} "
            f"linked=0x{segment['vmaddr']:016x} "
            f"candidate=0x{segment['low_base']:08x} "
            f"end=0x{segment['low_end']:08x} "
            f"vmsize=0x{segment['vmsize']:x} "
            f"filesize=0x{segment['filesize']:x}"
        )
    print(
        "IMPORTANT: non-overlap and 32-bit addressability are necessary checks, "
        "not proof of XNU relocation, kernel-collection, firmware-memory-map, "
        "or boot_args correctness. This tool never loads or executes the kernel."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
