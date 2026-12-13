#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${XNU_ENTRY_OUT_DIR:-$ROOT/build/boot-probes}"
LOG_DIR="${XNU_ENTRY_LOG_DIR:-$ROOT/build/logs/xnu-entry-contract}"
QEMU_BIN="${QEMU_BIN:-qemu-system-x86_64}"
TIMEOUT_SECONDS="${XNU_ENTRY_TIMEOUT_SECONDS:-15}"

for tool in as ld readelf python3 timeout "$QEMU_BIN"; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required tool: $tool" >&2
        exit 2
    }
done

mkdir -p "$OUT_DIR" "$LOG_DIR"
OBJ="$OUT_DIR/xnu-entry-contract.o"
IMAGE="$OUT_DIR/xnu-entry-contract.elf"
LOG="$LOG_DIR/xnu-entry-contract.log"
QEMU_LOG="$LOG_DIR/qemu.log"

as --32 -o "$OBJ" "$ROOT/boot/probes/xnu-entry-contract.S"
ld -m elf_i386 -T "$ROOT/boot/probes/xnu-entry-contract.ld" -o "$IMAGE" "$OBJ"
readelf -h "$IMAGE" > "$OUT_DIR/readelf-header.txt"

# Check ELF32/i386, ensure each PT_LOAD fits below 4 GiB, and verify the
# Multiboot v1 header is present in the first 8192 bytes of the file.
python3 - "$IMAGE" <<'PY'
import struct
import sys

path = sys.argv[1]
data = open(path, "rb").read()
if len(data) < 52 or data[:5] != b"\x7fELF\x01":
    raise SystemExit("entry probe is not ELF32")
if data[5] != 1:
    raise SystemExit("entry probe is not little-endian ELF")
header = struct.unpack_from("<16sHHIIIIIHHHHHH", data, 0)
machine = header[2]
phoff = header[5]
phentsize = header[9]
phnum = header[10]
if machine != 3:
    raise SystemExit(f"expected EM_386 ELF, got e_machine={machine}")
if phentsize < 32 or phoff + phentsize * phnum > len(data):
    raise SystemExit("invalid ELF32 program-header table")
for index in range(phnum):
    off = phoff + index * phentsize
    p_type, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_flags, p_align = struct.unpack_from("<IIIIIIII", data, off)
    if p_type == 1 and (p_paddr > 0xFFFFFFFF or p_memsz > 0x100000000 - p_paddr):
        raise SystemExit(f"PT_LOAD segment {index} is not entirely below 4 GiB")
limit = min(len(data), 8192)
found = False
for offset in range(0, max(0, limit - 11), 4):
    magic, flags, checksum = struct.unpack_from("<III", data, offset)
    if magic == 0x1BADB002 and ((magic + flags + checksum) & 0xFFFFFFFF) == 0:
        print(f"Valid Multiboot v1 header at file offset 0x{offset:x}; all PT_LOAD segments below 4 GiB.")
        found = True
        break
if not found:
    raise SystemExit("valid Multiboot v1 header not found in first 8192 bytes")
PY

set +e
timeout --signal=TERM "$TIMEOUT_SECONDS" "$QEMU_BIN" \
    -machine pc,accel=tcg -cpu qemu64 -m 128M \
    -kernel "$IMAGE" \
    -display none -monitor none -serial none -no-reboot \
    -debugcon "file:$LOG" -global isa-debugcon.iobase=0xe9 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    >"$QEMU_LOG" 2>&1
QEMU_STATUS=$?
set -e

if [[ "$QEMU_STATUS" -ne 33 ]]; then
    echo "QEMU entry-contract probe failed (status $QEMU_STATUS)." >&2
    [[ -f "$LOG" ]] && cat "$LOG" >&2
    [[ -s "$QEMU_LOG" ]] && cat "$QEMU_LOG" >&2
    exit 1
fi

if ! grep -Fq "DEBXNU_XNU_ENTRY_CONTRACT_PASS:" "$LOG"; then
    cat "$LOG" >&2
    echo "QEMU exited with the expected debug-exit status but no PASS marker." >&2
    exit 1
fi

echo "XNU 32-bit entry contract probe passed under QEMU."
cat "$LOG"
echo "ELF and QEMU logs saved in: $LOG_DIR"
echo "This validates the protected-mode entry contract only; it is not a UEFI trampoline or an XNU boot."
