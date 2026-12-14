#!/usr/bin/env python3
"""Validate the x86_64 MH_FILESET kernel collection built for DebXNU bring-up.

This is an offline structural check. It does not prove that XNU can boot.
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_X86_64 = 0x01000007
MH_FILESET = 0xC
MH_DYLIB_IN_CACHE = 0x80000000
LC_SEGMENT_64 = 0x19
LC_UNIXTHREAD = 0x5
LC_DYLD_CHAINED_FIXUPS = 0x80000034
LC_FILESET_ENTRY = 0x80000035
X86_THREAD_STATE64 = 4
X86_THREAD_STATE64_COUNT = 42
X86_THREAD_STATE64_RIP_INDEX = 16
HEADER = struct.Struct("<IiiIIIII")
LOAD_COMMAND = struct.Struct("<II")
SEGMENT_64 = struct.Struct("<II16sQQQQiiII")
FILESET_ENTRY = struct.Struct("<IIQQII")
LINKEDIT_DATA = struct.Struct("<IIII")
U64_MAX = (1 << 64) - 1


class CollectionError(ValueError):
    pass


def inspect(path: Path) -> dict[str, object]:
    data = path.read_bytes()
    if len(data) < HEADER.size:
        raise CollectionError("file is smaller than a 64-bit Mach-O header")

    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, _reserved = HEADER.unpack_from(data)
    if magic != MH_MAGIC_64:
        raise CollectionError(f"unexpected Mach-O magic 0x{magic:08x}")
    if cputype != CPU_TYPE_X86_64:
        raise CollectionError(f"wrong CPU type 0x{cputype & 0xffffffff:08x}; expected x86_64")
    if filetype != MH_FILESET:
        raise CollectionError(f"wrong file type 0x{filetype:08x}; expected MH_FILESET")
    if (flags & MH_DYLIB_IN_CACHE) == 0:
        raise CollectionError("top-level header is missing MH_DYLIB_IN_CACHE")
    if not ncmds:
        raise CollectionError("fileset header has no load commands")
    if sizeofcmds > len(data) - HEADER.size:
        raise CollectionError("load-command table extends beyond end of file")
    if ncmds > sizeofcmds // LOAD_COMMAND.size:
        raise CollectionError("load-command count cannot fit in the command table")

    cursor = HEADER.size
    end = HEADER.size + sizeofcmds
    segments: list[dict[str, int | str]] = []
    fileset_entries: list[dict[str, int | str]] = []
    fixups: list[tuple[int, int]] = []
    entry_rip: int | None = None

    for index in range(ncmds):
        if cursor > end - LOAD_COMMAND.size:
            raise CollectionError(f"load command {index} header is truncated")
        cmd, cmdsize = LOAD_COMMAND.unpack_from(data, cursor)
        if cmdsize < LOAD_COMMAND.size or cmdsize % 8:
            raise CollectionError(f"load command {index} has invalid size {cmdsize}")
        if cmdsize > end - cursor:
            raise CollectionError(f"load command {index} extends beyond command table")

        if cmd == LC_SEGMENT_64:
            if cmdsize < SEGMENT_64.size:
                raise CollectionError(f"segment command {index} is undersized")
            (_, _, raw_name, vmaddr, vmsize, fileoff, filesize,
             _maxprot, _initprot, nsects, _segflags) = SEGMENT_64.unpack_from(data, cursor)
            name = raw_name.split(b"\0", 1)[0].decode("ascii", errors="replace")
            section_bytes = cmdsize - SEGMENT_64.size
            if section_bytes % 80 or nsects != section_bytes // 80:
                raise CollectionError(f"segment {name!r} has inconsistent section table")
            if filesize > vmsize:
                raise CollectionError(f"segment {name!r} filesize exceeds vmsize")
            if vmaddr > U64_MAX - vmsize:
                raise CollectionError(f"segment {name!r} virtual range overflows")
            if fileoff > len(data) or filesize > len(data) - fileoff:
                raise CollectionError(f"segment {name!r} file range is out of bounds")
            if vmsize:
                segments.append({
                    "name": name,
                    "vmaddr": vmaddr,
                    "vmsize": vmsize,
                    "fileoff": fileoff,
                    "filesize": filesize,
                })

        elif cmd == LC_FILESET_ENTRY:
            if cmdsize < FILESET_ENTRY.size:
                raise CollectionError(f"fileset entry {index} is undersized")
            _, _, vmaddr, fileoff, entry_id_off, reserved = FILESET_ENTRY.unpack_from(data, cursor)
            if reserved != 0:
                raise CollectionError(f"fileset entry {index} has non-zero reserved field")
            if entry_id_off < FILESET_ENTRY.size or entry_id_off >= cmdsize:
                raise CollectionError(f"fileset entry {index} has invalid entry_id offset")
            raw_id = data[cursor + entry_id_off:cursor + cmdsize]
            nul = raw_id.find(b"\0")
            if nul < 0:
                raise CollectionError(f"fileset entry {index} identifier is not NUL-terminated")
            identifier = raw_id[:nul].decode("ascii", errors="strict")
            if fileoff >= len(data):
                raise CollectionError(f"fileset entry {identifier!r} fileoff is outside the collection")
            fileset_entries.append({"id": identifier, "vmaddr": vmaddr, "fileoff": fileoff})

        elif cmd == LC_DYLD_CHAINED_FIXUPS:
            if cmdsize < LINKEDIT_DATA.size:
                raise CollectionError("LC_DYLD_CHAINED_FIXUPS is undersized")
            _, _, dataoff, datasize = LINKEDIT_DATA.unpack_from(data, cursor)
            if dataoff > len(data) or datasize > len(data) - dataoff:
                raise CollectionError("chained-fixups payload is outside the collection")
            if datasize < 4:
                raise CollectionError("chained-fixups payload is too small")
            fixups.append((dataoff, datasize))

        elif cmd == LC_UNIXTHREAD:
            state_cursor = cursor + LOAD_COMMAND.size
            command_end = cursor + cmdsize
            while state_cursor <= command_end - 8:
                flavor, count = struct.unpack_from("<II", data, state_cursor)
                state_cursor += 8
                state_size = count * 4
                if state_size > command_end - state_cursor:
                    raise CollectionError("LC_UNIXTHREAD state is out of bounds")
                if flavor == X86_THREAD_STATE64:
                    if count < X86_THREAD_STATE64_COUNT or entry_rip is not None:
                        raise CollectionError("LC_UNIXTHREAD state is undersized or duplicated")
                    entry_rip = struct.unpack_from(
                        "<Q", data, state_cursor + X86_THREAD_STATE64_RIP_INDEX * 8
                    )[0]
                state_cursor += state_size
            if state_cursor != command_end:
                raise CollectionError("LC_UNIXTHREAD has malformed trailing data")

        cursor += cmdsize

    if cursor != end:
        raise CollectionError("load commands do not consume sizeofcmds exactly")
    if not segments:
        raise CollectionError("fileset has no segment commands")
    kernel_entries = [e for e in fileset_entries if e["id"] == "com.apple.kernel"]
    if len(kernel_entries) != 1:
        raise CollectionError(f"expected one com.apple.kernel entry, found {len(kernel_entries)}")
    kernel_entry = kernel_entries[0]
    if int(kernel_entry["fileoff"]) != 0:
        raise CollectionError("kernel fileset entry must point at file offset zero")
    zero_file_segments = [s for s in segments if int(s["fileoff"]) == 0 and int(s["filesize"]) > 0]
    if not zero_file_segments:
        raise CollectionError("no file-backed segment begins at file offset zero")
    if not any(int(s["vmaddr"]) == int(kernel_entry["vmaddr"]) for s in zero_file_segments):
        raise CollectionError("com.apple.kernel entry VM address does not match the fileoff-zero segment")
    if not fixups:
        raise CollectionError("collection has no LC_DYLD_CHAINED_FIXUPS command")
    if entry_rip is None or entry_rip == 0:
        raise CollectionError("collection has no x86_64 LC_UNIXTHREAD entry point")
    if not any(
        entry_rip >= int(s["vmaddr"]) and
        entry_rip - int(s["vmaddr"]) < int(s["filesize"])
        for s in segments
    ):
        raise CollectionError(f"entry point 0x{entry_rip:016x} is outside file-backed segments")

    nonempty = [s for s in segments if int(s["vmsize"]) > 0]
    low = min(int(s["vmaddr"]) for s in nonempty)
    high = max(int(s["vmaddr"]) + int(s["vmsize"]) for s in nonempty)
    low32 = low & 0xFFFFFFFF
    high32 = (high - 1) & 0xFFFFFFFF
    if high32 < low32:
        raise CollectionError("segment span wraps the x86 low 32-bit physical alias")
    if high - low >= (1 << 32):
        raise CollectionError("segment span is 4 GiB or larger")

    return {
        "size": len(data),
        "cputype": cputype,
        "cpusubtype": cpusubtype,
        "flags": flags,
        "segments": segments,
        "fileset_entries": fileset_entries,
        "kernel_entry": kernel_entry,
        "entry_rip": entry_rip,
        "fixups": fixups,
        "low": low,
        "high": high,
        "low32": low32,
        "high32": high32,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("collection", type=Path, help="path to kernel-only or full kernel collection")
    parser.add_argument("--expect-low32-base", type=lambda x: int(x, 0))
    parser.add_argument("--max-low32-end", type=lambda x: int(x, 0))
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--require-kernel-only", action="store_true")
    group.add_argument(
        "--require-boot-kexts",
        action="store_true",
        help="require IOACPIFamily, AppleAPIC and the generic x86 platform expert entries",
    )
    args = parser.parse_args()

    try:
        result = inspect(args.collection)
        entries = result["fileset_entries"]
        assert isinstance(entries, list)
        kernel_entries = [e for e in entries if e["id"] == "com.apple.kernel"]
        non_kernel_entries = [e for e in entries if e["id"] != "com.apple.kernel"]
        if args.require_kernel_only and non_kernel_entries:
            raise CollectionError(
                "bring-up payload is not kernel-only; unexpected entries: " +
                ", ".join(str(e["id"]) for e in non_kernel_entries)
            )
        if args.require_boot_kexts:
            required = (
                "com.apple.iokit.IOACPIFamily",
                "com.apple.driver.AppleAPIC",
                "com.apple.kext.AppleI386GenericPlatform",
            )
            for identifier in required:
                count = sum(1 for entry in non_kernel_entries if entry["id"] == identifier)
                if count != 1:
                    raise CollectionError(
                        f"expected exactly one {identifier} fileset entry, found {count}"
                    )
        if args.expect_low32_base is not None and result["low32"] != args.expect_low32_base:
            raise CollectionError(
                f"low 32-bit alias base 0x{result['low32']:x} does not match "
                f"expected 0x{args.expect_low32_base:x}"
            )
        if args.max_low32_end is not None and result["high32"] + 1 > args.max_low32_end:
            raise CollectionError(
                f"low 32-bit alias end 0x{result['high32'] + 1:x} exceeds "
                f"limit 0x{args.max_low32_end:x}"
            )
    except (OSError, CollectionError, UnicodeDecodeError) as exc:
        print(f"Kernel collection validation FAILED: {exc}", file=sys.stderr)
        return 1

    print(f"Kernel collection validation PASSED: {args.collection}")
    print(f"Size: {result['size']} bytes; architecture: x86_64; filetype: MH_FILESET")
    print(f"Low 32-bit alias span: 0x{result['low32']:08x}-0x{result['high32'] + 1:08x}")
    print(f"XNU entry point: 0x{result['entry_rip']:016x}")
    print(f"Fileset entries: {len(entries)}; kernel entries: {len(kernel_entries)}")
    print(f"Chained-fixups commands: {len(result['fixups'])}; segments: {len(result['segments'])}")
    for entry in entries:
        print(f"  {entry['id']:<48} vmaddr=0x{entry['vmaddr']:x} fileoff=0x{entry['fileoff']:x}")
    if args.require_boot_kexts:
        print("Required boot KEXT entries: IOACPIFamily, AppleAPIC, AppleI386GenericPlatform")
    print("Note: structure validation only; it does not prove a successful XNU boot.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
