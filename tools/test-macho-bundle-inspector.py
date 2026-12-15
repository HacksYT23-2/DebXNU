#!/usr/bin/env python3
"""Unit tests for tools/inspect-macho-bundle.py."""
from __future__ import annotations

import importlib.util
import struct
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location(
    "inspect_macho_bundle", ROOT / "inspect-macho-bundle.py"
)
assert SPEC is not None and SPEC.loader is not None
INSPECTOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(INSPECTOR)

HEADER = struct.Struct("<IiiIIIII")
LOAD_COMMAND = struct.Struct("<II")
COMMAND = LOAD_COMMAND.pack(0x1, LOAD_COMMAND.size)


def make_bundle(
    path: Path,
    *,
    magic: int = INSPECTOR.MH_MAGIC_64,
    cputype: int = INSPECTOR.CPU_TYPE_X86_64,
    filetype: int = INSPECTOR.MH_BUNDLE,
    command: bytes = COMMAND,
    declared_command_bytes: int | None = None,
) -> None:
    size = len(command) if declared_command_bytes is None else declared_command_bytes
    header = HEADER.pack(
        magic, cputype, 3, filetype, 1, size, 0, 0
    )
    path.write_bytes(header + command)


class MachOBundleInspectorTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name) / "test.kext"

    def tearDown(self) -> None:
        self.temp.cleanup()

    def test_accepts_thin_x86_64_mh_bundle(self) -> None:
        make_bundle(self.path)
        result = INSPECTOR.inspect(self.path)
        self.assertEqual(result["filetype"], INSPECTOR.MH_BUNDLE)
        self.assertEqual(result["cputype"], INSPECTOR.CPU_TYPE_X86_64)

    def test_rejects_mh_kext_bundle(self) -> None:
        make_bundle(self.path, filetype=INSPECTOR.MH_KEXT_BUNDLE)
        with self.assertRaisesRegex(INSPECTOR.MachOError, "MH_KEXT_BUNDLE"):
            INSPECTOR.inspect(self.path)

    def test_rejects_wrong_architecture(self) -> None:
        make_bundle(self.path, cputype=0x0100000C)
        with self.assertRaisesRegex(INSPECTOR.MachOError, "expected x86_64"):
            INSPECTOR.inspect(self.path)

    def test_rejects_non_64_bit_mach_o(self) -> None:
        make_bundle(self.path, magic=0xFEEDFACE)
        with self.assertRaisesRegex(INSPECTOR.MachOError, "MH_MAGIC_64"):
            INSPECTOR.inspect(self.path)

    def test_rejects_truncated_command_table(self) -> None:
        make_bundle(self.path, declared_command_bytes=16)
        with self.assertRaisesRegex(INSPECTOR.MachOError, "beyond end of file"):
            INSPECTOR.inspect(self.path)

    def test_rejects_malformed_load_command_size(self) -> None:
        make_bundle(self.path, command=LOAD_COMMAND.pack(0x1, 7))
        with self.assertRaisesRegex(INSPECTOR.MachOError, "invalid size"):
            INSPECTOR.inspect(self.path)


if __name__ == "__main__":
    unittest.main(verbosity=2)
