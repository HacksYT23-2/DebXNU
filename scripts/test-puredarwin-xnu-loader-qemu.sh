#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EFI_IMAGE="${XNU_LOADER_EFI:-$ROOT/build/xnu-loader/BOOTX64.EFI}"
XNU_COLLECTION="${XNU_COLLECTION:-${XNU_KERNEL:-}}"
QEMU_BIN="${QEMU_BIN:-qemu-system-x86_64}"
OVMF_CODE="${OVMF_CODE:-/usr/share/OVMF/OVMF_CODE_4M.fd}"
OVMF_VARS="${OVMF_VARS:-/usr/share/OVMF/OVMF_VARS_4M.fd}"
QEMU_MEMORY="${QEMU_MEMORY:-4096M}"
QEMU_CPU="${QEMU_CPU:-max}"
QEMU_SMP="${QEMU_SMP:-2}"
QEMU_DEBUG_FLAGS="${QEMU_DEBUG_FLAGS:-guest_errors,cpu_reset}"
QEMU_BOOT_ARGS="${QEMU_BOOT_ARGS:--v debug=0x219 keepsyms=1 serial=3 gopconsole=1}"
XNU_REQUIRE_KERNEL_ONLY="${XNU_REQUIRE_KERNEL_ONLY:-1}"
XNU_REQUIRE_BOOT_KEXTS="${XNU_REQUIRE_BOOT_KEXTS:-0}"
TIMEOUT_SECONDS="${QEMU_TIMEOUT_SECONDS:-45}"
LOG_DIR="${QEMU_LOG_DIR:-$ROOT/build/logs/puredarwin-xnu-loader}"
SERIAL_LOG="$LOG_DIR/serial.log"
QEMU_LOG="$LOG_DIR/qemu.log"
DEBUG_LOG="$LOG_DIR/qemu-debug.log"

[[ -s "$EFI_IMAGE" ]] || {
    echo "Candidate loader EFI image not found: $EFI_IMAGE" >&2
    echo "Run: make build-puredarwin-xnu-loader" >&2
    exit 2
}
[[ -n "$XNU_COLLECTION" && -s "$XNU_COLLECTION" ]] || {
    echo "Set XNU_COLLECTION to the validated kernel-only MH_FILESET artifact." >&2
    exit 2
}
[[ "$QEMU_SMP" =~ ^[1-9][0-9]*$ ]] || { echo "QEMU_SMP must be a positive integer." >&2; exit 2; }
[[ "$XNU_REQUIRE_KERNEL_ONLY" == "0" || "$XNU_REQUIRE_KERNEL_ONLY" == "1" ]] || {
    echo "XNU_REQUIRE_KERNEL_ONLY must be 0 or 1." >&2; exit 2;
}
[[ "$XNU_REQUIRE_BOOT_KEXTS" == "0" || "$XNU_REQUIRE_BOOT_KEXTS" == "1" ]] || {
    echo "XNU_REQUIRE_BOOT_KEXTS must be 0 or 1." >&2; exit 2;
}
if [[ "$XNU_REQUIRE_KERNEL_ONLY" == "1" && "$XNU_REQUIRE_BOOT_KEXTS" == "1" ]]; then
    echo "A kernel-only collection cannot also require boot KEXTs." >&2
    exit 2
fi

for tool in "$QEMU_BIN" timeout python3; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required test tool: $tool" >&2
        exit 2
    }
done
for path in "$OVMF_CODE" "$OVMF_VARS"; do
    [[ -f "$path" ]] || {
        echo "OVMF firmware file not found: $path" >&2
        exit 2
    }
done

INSPECT_ARGS=(
    --expect-low32-base "${XNU_EXPECT_LOW32_BASE:-0x900000}"
    --max-low32-end "${XNU_MAX_LOW32_END:-0x2800000}"
)
if [[ "$XNU_REQUIRE_KERNEL_ONLY" == "1" ]]; then
    INSPECT_ARGS+=(--require-kernel-only)
fi
if [[ "$XNU_REQUIRE_BOOT_KEXTS" == "1" ]]; then
    INSPECT_ARGS+=(--require-boot-kexts)
fi
python3 "$ROOT/tools/inspect-kernel-collection.py" "${INSPECT_ARGS[@]}" "$XNU_COLLECTION"
mkdir -p "$LOG_DIR"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/debxnu-xnu-loader.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
ESP="$TMP/esp"
mkdir -p "$ESP/EFI/BOOT"
install -m 0644 "$EFI_IMAGE" "$ESP/EFI/BOOT/BOOTX64.EFI"
install -m 0644 "$XNU_COLLECTION" "$ESP/EFI/BOOT/kernel"
printf '%s\n' "$QEMU_BOOT_ARGS" > "$ESP/EFI/BOOT/boot-args.txt"
cp "$OVMF_VARS" "$TMP/OVMF_VARS.fd"

rm -f "$SERIAL_LOG" "$QEMU_LOG" "$DEBUG_LOG"
echo "Starting candidate PureDarwin loader under QEMU/OVMF."
echo "Kernel collection input: $XNU_COLLECTION"
echo "ESP is temporary: $ESP"
echo "No host disk or EFI partition is modified."

set +e
timeout --signal=TERM --kill-after=5s "${TIMEOUT_SECONDS}s" \
    "$QEMU_BIN" \
    -machine q35,accel=tcg \
    -cpu "$QEMU_CPU" \
    -smp "$QEMU_SMP" \
    -m "$QEMU_MEMORY" \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$TMP/OVMF_VARS.fd" \
    -drive "format=raw,file=fat:rw:$ESP" \
    -boot order=c \
    -serial "file:$SERIAL_LOG" \
    -monitor none \
    -display none \
    -no-reboot -no-shutdown \
    -d "$QEMU_DEBUG_FLAGS" -D "$DEBUG_LOG" \
    >"$QEMU_LOG" 2>&1
QEMU_STATUS=$?
set -e

if [[ "$QEMU_STATUS" -ne 0 && "$QEMU_STATUS" -ne 124 && "$QEMU_STATUS" -ne 137 ]]; then
    echo "QEMU exited with status $QEMU_STATUS." >&2
    cat "$QEMU_LOG" >&2 || true
    exit "$QEMU_STATUS"
fi

if [[ ! -s "$SERIAL_LOG" ]]; then
    echo "No serial output captured. See $QEMU_LOG and $DEBUG_LOG." >&2
    exit 1
fi

if ! grep -Fq "XNU destination passed UEFI map check" "$SERIAL_LOG"; then
    echo "The loader did not confirm a safe, reclaimable physical destination." >&2
    echo "Refusing to treat this as a handoff attempt." >&2
    tail -n 100 "$SERIAL_LOG" >&2 || true
    exit 1
fi

if ! grep -Fqi "jumping to kernel" "$SERIAL_LOG"; then
    echo "Candidate loader did not emit its kernel-jump marker." >&2
    echo "Serial log: $SERIAL_LOG" >&2
    tail -n 100 "$SERIAL_LOG" >&2 || true
    exit 1
fi

echo "RESULT: candidate loader reached its pre-jump marker."

if ! grep -Fq "Darwin Kernel Version" "$SERIAL_LOG"; then
    echo "FAIL: the Darwin kernel banner was not observed after handoff." >&2
    tail -n 140 "$SERIAL_LOG" >&2 || true
    exit 1
fi

if ! grep -Fq "DEBXNU: read_random using early PRNG (QEMU bring-up only)" "$SERIAL_LOG"; then
    echo "FAIL: the explicitly requested QEMU-only early-PRNG fallback was not observed." >&2
    tail -n 140 "$SERIAL_LOG" >&2 || true
    exit 1
fi

if grep -Eqi 'panic\(cpu|Debugger: Unexpected kernel trap|Debugger called: <panic>|Triple fault|MACH Reboot' "$SERIAL_LOG" "$DEBUG_LOG"; then
    echo "FAIL: XNU emitted a panic, trap, or reboot marker after handoff." >&2
    tail -n 180 "$SERIAL_LOG" >&2 || true
    exit 1
fi

if [[ "$XNU_REQUIRE_BOOT_KEXTS" == "1" ]]; then
    for marker in ">>>   registered nub 'io-apic'" ">>>   registered nub 'pci'"; do
        if ! grep -Fq "$marker" "$SERIAL_LOG"; then
            echo "FAIL: generic platform expert did not register expected platform nub: $marker" >&2
            tail -n 180 "$SERIAL_LOG" >&2 || true
            exit 1
        fi
    done
    echo "RESULT: generic x86 platform expert registered its IOAPIC and PCI nubs."
fi

echo "RESULT: XNU banner reached and the QEMU-only PRNG fallback ran without a detected panic during this bounded probe."
echo "LIMIT: this does not prove a complete boot, mounted root filesystem, or usable userspace."
echo "QEMU exit status: $QEMU_STATUS (timeout is expected for this bounded probe)."
echo "Serial log: $SERIAL_LOG"
echo "QEMU log: $QEMU_LOG"
echo "QEMU debug log: $DEBUG_LOG"
