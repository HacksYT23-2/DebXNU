#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/uefi-transition-probe/BOOTX64.EFI"
QEMU_BIN="${QEMU_BIN:-qemu-system-x86_64}"
QEMU_DATA_DIR="${QEMU_DATA_DIR:-/usr/share/qemu}"
SEA_BIOS_DIR="${SEA_BIOS_DIR:-/usr/share/seabios}"
OVMF_CODE="${OVMF_CODE:-/usr/share/OVMF/OVMF_CODE_4M.fd}"
OVMF_VARS="${OVMF_VARS:-/usr/share/OVMF/OVMF_VARS_4M.fd}"
TIMEOUT_SECONDS="${QEMU_TIMEOUT_SECONDS:-15}"
LOG_DIR="${QEMU_TRANSITION_LOG_DIR:-$ROOT/build/logs/uefi-transition-probe}"

[[ -s "$APP" ]] || { echo "Build the transition app first: make build-uefi-transition-probe" >&2; exit 2; }
command -v "$QEMU_BIN" >/dev/null || { echo "Missing QEMU executable: $QEMU_BIN" >&2; exit 2; }
command -v timeout >/dev/null || { echo "Missing timeout utility." >&2; exit 2; }
for path in "$OVMF_CODE" "$OVMF_VARS"; do
    [[ -f "$path" ]] || { echo "OVMF firmware file not found: $path" >&2; exit 2; }
done
[[ -d "$QEMU_DATA_DIR" ]] || { echo "QEMU data directory not found: $QEMU_DATA_DIR" >&2; exit 2; }
mkdir -p "$LOG_DIR"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/debxnu-transition.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
ESP="$TMP/esp"
mkdir -p "$ESP/EFI/BOOT" "$TMP/qemu-data"
cp "$APP" "$ESP/EFI/BOOT/BOOTX64.EFI"
find "$QEMU_DATA_DIR" -mindepth 1 -maxdepth 1 -exec ln -s '{}' "$TMP/qemu-data/" \;
if [[ ! -e "$TMP/qemu-data/vgabios-stdvga.bin" && -f "$SEA_BIOS_DIR/vgabios-stdvga.bin" ]]; then
    ln -s "$SEA_BIOS_DIR/vgabios-stdvga.bin" "$TMP/qemu-data/vgabios-stdvga.bin"
fi
cp "$OVMF_VARS" "$TMP/OVMF_VARS.fd"

SERIAL_LOG="$LOG_DIR/serial.log"
DEBUG_LOG="$LOG_DIR/debugcon.log"
QEMU_LOG="$LOG_DIR/qemu.log"
set +e
timeout --signal=TERM "${TIMEOUT_SECONDS}s" "$QEMU_BIN" \
    -L "$TMP/qemu-data" \
    -machine q35,accel=tcg -cpu qemu64 -m 512M \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$TMP/OVMF_VARS.fd" \
    -drive "format=raw,file=fat:rw:$ESP" \
    -serial stdio -display none -no-reboot -no-shutdown \
    -d guest_errors,cpu_reset -D "$QEMU_LOG.debug" \
    -debugcon "file:$DEBUG_LOG" -global isa-debugcon.iobase=0xe9 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    >"$SERIAL_LOG" 2>"$QEMU_LOG"
QEMU_STATUS=$?
set -e

if [[ -f "$QEMU_LOG.debug" ]]; then
    mv "$QEMU_LOG.debug" "$LOG_DIR/qemu-debug.log"
fi

if [[ "$QEMU_STATUS" -ne 33 ]]; then
    echo "UEFI transition test failed (QEMU exit status $QEMU_STATUS)." >&2
    [[ -s "$SERIAL_LOG" ]] && cat "$SERIAL_LOG" >&2
    [[ -s "$DEBUG_LOG" ]] && cat "$DEBUG_LOG" >&2
    [[ -s "$QEMU_LOG" ]] && cat "$QEMU_LOG" >&2
    exit 1
fi
if ! grep -Fq "DEBXNU_UEFI_LONGMODE_EXIT_PASS:" "$DEBUG_LOG"; then
    cat "$DEBUG_LOG" >&2
    echo "QEMU exited through isa-debug-exit but the transition PASS marker is missing." >&2
    exit 1
fi

echo "UEFI long-mode exit probe passed under QEMU/OVMF."
cat "$DEBUG_LOG"
echo "Logs saved in: $LOG_DIR"
echo "This test does not load or execute XNU."
