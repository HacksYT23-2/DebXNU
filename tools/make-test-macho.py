#!/usr/bin/env python3
"""Create small Mach-O fixtures for Debxnu parser tests."""
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_X86_64 = 0x01000007
MH_EXECUTE = 0x2
LC_SEGMENT_64 = 0x19
LC_UNIXTHREAD = 0x5
X86_THREAD_STATE64 = 4

header_size = 32
segment_size = 72
thread_state_count = 42  # x86_THREAD_STATE64_COUNT in the pinned XNU headers
thread_command_size = 8 + 8 + thread_state_count * 4
file_size = header_size + segment_size + thread_command_size
mode = sys.argv[2] if len(sys.argv) > 2 else "valid"

cputype = CPU_TYPE_X86_64
vmaddr = 0x100000
vmsize = 0x1000
fileoff = 0
filesize = file_size
nsects = 0
cmdsize = segment_size
entry_rip = vmaddr
actual_thread_state_count = thread_state_count

if mode == "--invalid-arch":
    cputype = 0x0100000C  # ARM64
elif mode == "--invalid-segment":
    filesize = file_size + 1
elif mode == "--invalid-vmsize":
    vmsize = 1
elif mode == "--invalid-nsects":
    nsects = 1  # No section_64 storage fits in this 72-byte command.
elif mode == "--invalid-vm-overflow":
    vmaddr = (1 << 64) - 0x800
    entry_rip = vmaddr
elif mode == "--invalid-cmdsize":
    cmdsize = 64
elif mode == "--invalid-entry":
    entry_rip = 0xDEADBEEF
elif mode == "--invalid-thread-state":
    actual_thread_state_count = thread_state_count - 1
else:
    if mode != "valid":
        raise SystemExit(f"unknown fixture mode: {mode}")

header = struct.pack(
    "<IiiIIIII",
    MH_MAGIC_64, cputype, 3, MH_EXECUTE, 2,
    segment_size + thread_command_size, 0, 0
)
segment = struct.pack(
    "<II16sQQQQiiII",
    LC_SEGMENT_64, cmdsize, b"__TEXT",
    vmaddr, vmsize, fileoff, filesize,
    7, 5, nsects, 0,
)
state = [0] * (thread_state_count // 2)
state[16] = entry_rip
thread_command = struct.pack("<IIII", LC_UNIXTHREAD, thread_command_size,
                             X86_THREAD_STATE64, actual_thread_state_count)
thread_command += struct.pack("<" + "Q" * len(state), *state)

destination = Path(sys.argv[1])
destination.parent.mkdir(parents=True, exist_ok=True)
destination.write_bytes(header + segment + thread_command)
