#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/uefi/BOOTX64.EFI"
QEMU_BIN="${QEMU_BIN:-qemu-system-x86_64}"
QEMU_DATA_DIR="${QEMU_DATA_DIR:-/usr/share/qemu}"
SEA_BIOS_DIR="${SEA_BIOS_DIR:-/usr/share/seabios}"
OVMF_CODE="${OVMF_CODE:-/usr/share/OVMF/OVMF_CODE_4M.fd}"
OVMF_VARS="${OVMF_VARS:-/usr/share/OVMF/OVMF_VARS_4M.fd}"
TIMEOUT_SECONDS="${QEMU_TIMEOUT_SECONDS:-10}"
QEMU_MEMORY="${QEMU_MEMORY:-8G}"
QEMU_CPU="${QEMU_CPU:-qemu64}"
LOG_DIR="${QEMU_LOG_DIR:-$ROOT/build/logs/uefi-test}"
XNU_KERNEL="${XNU_KERNEL:-}"

[[ -s "$APP" ]] || { echo "Build the UEFI app first: make build-uefi" >&2; exit 2; }
command -v "$QEMU_BIN" >/dev/null || { echo "Missing QEMU executable: $QEMU_BIN" >&2; exit 2; }
command -v timeout >/dev/null || { echo "Missing timeout utility." >&2; exit 2; }
command -v python3 >/dev/null || { echo "Missing python3." >&2; exit 2; }
for path in "$OVMF_CODE" "$OVMF_VARS"; do
    [[ -f "$path" ]] || { echo "OVMF firmware file not found: $path" >&2; exit 2; }
done
[[ -d "$QEMU_DATA_DIR" ]] || { echo "QEMU data directory not found: $QEMU_DATA_DIR" >&2; exit 2; }
mkdir -p "$LOG_DIR"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/debxnu-uefi.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
ESP="$TMP/esp"
mkdir -p "$ESP/EFI/BOOT" "$ESP/EFI/DEBXNU"
cp "$APP" "$ESP/EFI/BOOT/BOOTX64.EFI"
if [[ -n "$XNU_KERNEL" ]]; then
    [[ -s "$XNU_KERNEL" ]] || { echo "XNU_KERNEL is missing or empty: $XNU_KERNEL" >&2; exit 2; }
    python3 "$ROOT/tools/inspect-macho.py" "$XNU_KERNEL"
    cp "$XNU_KERNEL" "$ESP/EFI/DEBXNU/kernel.development"
    echo "Testing the real XNU artifact in validation-only mode: $XNU_KERNEL"
else
    python3 "$ROOT/tools/make-test-macho.py" "$ESP/EFI/DEBXNU/kernel.development"
    echo "Testing with the synthetic Mach-O fixture (set XNU_KERNEL=... to inspect a real XNU build)."
fi
mkdir -p "$TMP/qemu-data"
find "$QEMU_DATA_DIR" -mindepth 1 -maxdepth 1 -exec ln -s '{}' "$TMP/qemu-data/" \;
if [[ ! -e "$TMP/qemu-data/vgabios-stdvga.bin" && -f "$SEA_BIOS_DIR/vgabios-stdvga.bin" ]]; then
    ln -s "$SEA_BIOS_DIR/vgabios-stdvga.bin" "$TMP/qemu-data/vgabios-stdvga.bin"
fi

run_qemu() {
    local log_file="$1"
    local debug_log="${log_file%.log}.qemu.log"
    cp "$OVMF_VARS" "$TMP/OVMF_VARS.fd"
    set +e
    timeout "${TIMEOUT_SECONDS}s" "$QEMU_BIN" \
        -L "$TMP/qemu-data" \
        -machine q35,accel=tcg -cpu "$QEMU_CPU" -m "$QEMU_MEMORY" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        -drive "if=pflash,format=raw,file=$TMP/OVMF_VARS.fd" \
        -drive "format=raw,file=fat:rw:$ESP" \
        -serial stdio -display none -no-reboot -no-shutdown \
        -d guest_errors,cpu_reset -D "$debug_log" \
        >"$log_file" 2>&1
    local qemu_status=$?
    set -e
    cp "$log_file" "$LOG_DIR/$(basename "$log_file")"
    if [[ -f "$debug_log" ]]; then
        cp "$debug_log" "$LOG_DIR/$(basename "$debug_log")"
    fi
    if [[ "$qemu_status" -ne 0 && "$qemu_status" -ne 124 ]]; then
        cat "$log_file"
        echo "QEMU failed with exit status $qemu_status." >&2
        exit "$qemu_status"
    fi
}

run_qemu "$TMP/valid.log"
for expected in \
    "Debxnu UEFI loader prototype" \
    "Pinned XNU x86 boot_args ABI verified: revision 0, version 2, 4096 bytes" \
    "XNU kernel Mach-O 64 x86_64 header, segments, and entry validated" \
    "GOP: available" \
    "UEFI memory map: read successfully" \
    "Kernel handoff intentionally disabled; no storage writes performed."; do
    if ! grep -Fq "$expected" "$TMP/valid.log"; then
        cat "$TMP/valid.log"
        echo "Expected UEFI serial output was not observed: $expected" >&2
        exit 1
    fi
done

for invalid_fixture in --invalid-arch --invalid-segment --invalid-vmsize --invalid-nsects --invalid-vm-overflow --invalid-cmdsize --invalid-entry --invalid-thread-state; do
    python3 "$ROOT/tools/make-test-macho.py" "$ESP/EFI/DEBXNU/kernel.development" "$invalid_fixture"
    run_qemu "$TMP/${invalid_fixture#--}.log"
    if ! grep -Fq "XNU kernel image failed Mach-O validation" "$TMP/${invalid_fixture#--}.log"; then
        cat "$TMP/${invalid_fixture#--}.log"
        echo "The UEFI app did not reject fixture $invalid_fixture." >&2
        exit 1
    fi
done

echo "UEFI diagnostic app ran under QEMU/OVMF with valid and malformed Mach-O fixtures."
echo "QEMU memory: $QEMU_MEMORY; CPU: $QEMU_CPU"
echo "Logs saved in: $LOG_DIR"
echo "The test validates the kernel file only; it does not execute XNU."
