#!/usr/bin/env python3
"""Unit tests for the read-only XNU low-memory alias audit."""
from __future__ import annotations

import importlib.util
import struct
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("audit_xnu_layout", ROOT / "audit-xnu-layout.py")
assert SPEC and SPEC.loader
AUDIT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(AUDIT)

HEADER = struct.Struct("<IiiIIIII")
SEGMENT = struct.Struct("<II16sQQQQiiII")
THREAD_COUNT = 42
THREAD_COMMAND_SIZE = 8 + 8 + THREAD_COUNT * 4


def make_image(path: Path, segments: list[tuple[int, int]], entry_rip: int) -> None:
    header_size = HEADER.size
    command_bytes = len(segments) * SEGMENT.size + THREAD_COMMAND_SIZE
    first_data = header_size + command_bytes
    commands = bytearray()
    for index, (vmaddr, vmsize) in enumerate(segments):
        fileoff = first_data + index * 0x200
        commands.extend(SEGMENT.pack(
            AUDIT.LC_SEGMENT_64, SEGMENT.size, f"SEG{index}".encode(),
            vmaddr, vmsize, fileoff, 0x200, 7, 5, 0, 0,
        ))
    regs = [0] * (THREAD_COUNT // 2)
    regs[AUDIT.X86_THREAD_STATE64_RIP_INDEX] = entry_rip
    commands.extend(struct.pack("<IIII", AUDIT.LC_UNIXTHREAD,
                                THREAD_COMMAND_SIZE,
                                AUDIT.X86_THREAD_STATE64, THREAD_COUNT))
    commands.extend(struct.pack("<" + "Q" * len(regs), *regs))
    header = HEADER.pack(AUDIT.MH_MAGIC_64, AUDIT.CPU_TYPE_X86_64, 3,
                         AUDIT.MH_EXECUTE, len(segments) + 1,
                         len(commands), 0, 0)
    path.write_bytes(header + commands + bytes(len(segments) * 0x200))


class LayoutAuditTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name) / "kernel.development"

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_accepts_disjoint_candidate_ranges(self) -> None:
        make_image(self.path, [
            (0xFFFFFF8000100000, 0x1000),
            (0xFFFFFF8000200000, 0x2000),
        ], 0xFFFFFF8000100100)
        report = AUDIT.inspect_layout(self.path)
        self.assertEqual(report["entry_low"], 0x00100100)
        self.assertEqual(report["span_start"], 0x00100000)
        self.assertEqual(report["span_end"], 0x00202000)

    def test_rejects_candidate_overlap(self) -> None:
        make_image(self.path, [
            (0xFFFFFF8000100000, 0x3000),
            (0xFFFFFF8000102000, 0x1000),
        ], 0xFFFFFF8000100100)
        with self.assertRaisesRegex(AUDIT.LayoutError, "overlap"):
            AUDIT.inspect_layout(self.path)

    def test_rejects_range_crossing_4gib(self) -> None:
        make_image(self.path, [(0xFFFFFF80FFFFFFF0, 0x1000)],
                   0xFFFFFF80FFFFFFF0)
        with self.assertRaisesRegex(AUDIT.LayoutError, "4-GiB boundary"):
            AUDIT.inspect_layout(self.path)

    def test_rejects_entry_outside_file_backed_bytes(self) -> None:
        make_image(self.path, [(0xFFFFFF8000100000, 0x1000)],
                   0xFFFFFF8000100800)
        # The fixture's segment has only 16 file-backed bytes.
        with self.assertRaisesRegex(AUDIT.LayoutError, "file-backed"):
            AUDIT.inspect_layout(self.path)


if __name__ == "__main__":
    unittest.main(verbosity=2)
