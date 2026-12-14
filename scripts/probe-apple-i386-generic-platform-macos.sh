#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="${PUREDARWIN_PLATFORM_MANIFEST:-$ROOT/config/puredarwin-platform-sources.tsv}"
WORK="${PUREDARWIN_PLATFORM_WORK_DIR:-$ROOT/build/platform-expert-probe}"
SOURCE_DIR="$WORK/PureDarwin"
OUT="$WORK/output"
LOG="$WORK/compile.log"
SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
XNU_DIR="$ROOT/third_party/xnu"
EXPECTED_XNU_REVISION="a1e26a70f38d1d7daa7b49b258e2f8538ad81650"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "This probe requires macOS and the matching Xcode SDK." >&2
    exit 2
}
for tool in git xcrun clang++ file otool; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Required tool not found: $tool" >&2
        exit 2
    }
done
[[ -d "$XNU_DIR/.git" ]] || {
    echo "Run make fetch-xnu first." >&2
    exit 2
}
actual_xnu="$(git -C "$XNU_DIR" rev-parse HEAD)"
[[ "$actual_xnu" == "$EXPECTED_XNU_REVISION" ]] || {
    echo "Unexpected XNU revision: $actual_xnu" >&2
    exit 2
}

IFS=$'\t' read -r PUREDARWIN_REPO PUREDARWIN_REVISION PUREDARWIN_ROLE < <(
    awk -F '\t' '!/^[[:space:]]*#/ && NF >= 3 { print; exit }' "$MANIFEST"
)
[[ -n "${PUREDARWIN_REPO:-}" && -n "${PUREDARWIN_REVISION:-}" ]] || {
    echo "No PureDarwin source pin found in $MANIFEST" >&2
    exit 2
}

mkdir -p "$WORK" "$OUT"
if [[ ! -d "$SOURCE_DIR/.git" ]]; then
    mkdir -p "$SOURCE_DIR"
    git -C "$SOURCE_DIR" init
    git -C "$SOURCE_DIR" remote add origin "https://github.com/$PUREDARWIN_REPO.git"
    git -C "$SOURCE_DIR" sparse-checkout init --cone
    git -C "$SOURCE_DIR" sparse-checkout set \
        src/Kernel/Extensions/AppleI386GenericPlatform \
        src/Kernel/Extensions/AppleAPIC \
        src/Kernel/Extensions/IOACPIFamily
fi
git -C "$SOURCE_DIR" fetch --filter=blob:none --depth=1 origin "$PUREDARWIN_REVISION"
git -C "$SOURCE_DIR" checkout --detach FETCH_HEAD
actual_puredarwin="$(git -C "$SOURCE_DIR" rev-parse HEAD)"
[[ "$actual_puredarwin" == "$PUREDARWIN_REVISION" ]] || {
    echo "PureDarwin source pin mismatch: $actual_puredarwin" >&2
    exit 2
}

GENERIC="$SOURCE_DIR/src/Kernel/Extensions/AppleI386GenericPlatform"
APIC="$SOURCE_DIR/src/Kernel/Extensions/AppleAPIC"
ACPI="$SOURCE_DIR/src/Kernel/Extensions/IOACPIFamily"
[[ -s "$GENERIC/AppleI386PlatformExpert.cpp" ]]
[[ -s "$GENERIC/AppleI386CPU.cpp" ]]
[[ -s "$APIC/PICShared.h" ]]
[[ -d "$ACPI/include" ]]

KERNEL_FW="$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A"
PUBLIC_HEADERS="$KERNEL_FW/Headers"
PRIVATE_HEADERS="$KERNEL_FW/PrivateHeaders"
for path in "$PUBLIC_HEADERS" "$PRIVATE_HEADERS" "$SDKROOT/usr/local/include/kernel"; do
    [[ -d "$path" ]] || {
        echo "Missing XNU 11417 SDK header directory: $path" >&2
        echo "Run: SDKROOT=\"$SDKROOT\" make prepare-xnu-deps" >&2
        exit 2
    }
done

rm -f "$OUT/AppleI386CPU.o" "$OUT/AppleI386PlatformExpert.o" "$LOG"
{
    echo "DebXNU x86_64 generic platform expert source compatibility probe"
    echo "XNU revision: $actual_xnu"
    echo "XNU kernel version: 11417.121.6 (Darwin 24.5.0)"
    echo "PureDarwin repository: $PUREDARWIN_REPO"
    echo "PureDarwin revision: $actual_puredarwin"
    echo "PureDarwin role: $PUREDARWIN_ROLE"
    echo "SDKROOT: $SDKROOT"
    echo
} | tee "$LOG"

CXX="$(xcrun --sdk macosx --find clang++)"
COMMON_FLAGS=(
    -arch x86_64
    -isysroot "$SDKROOT"
    -mmacosx-version-min=10.15
    -fapple-kext
    -mno-red-zone
    -fno-stack-protector
    -fno-common
    -DKERNEL=1
    -DKERNEL_PRIVATE=1
    -DXNU_KERNEL_PRIVATE=1
    -DPEXPERT_KERNEL_PRIVATE=1
    -DTARGET_OS_OSX=1
    # Prefer the XNU build's kernel-private header overlay so machine-routine
    # typedefs match the exact pinned XNU source, not the public SDK stubs.
    -I"$SDKROOT/usr/local/include/kernel"
    -I"$PRIVATE_HEADERS"
    -I"$PUBLIC_HEADERS"
    -I"$SDKROOT/usr/local/include"
    -I"$GENERIC"
    -I"$APIC"
    -I"$ACPI/include"
)

compile_one() {
    local source="$1"
    local object="$2"
    {
        echo "=== COMPILING $source ==="
        printf '%q ' "$CXX" "${COMMON_FLAGS[@]}" -c "$source" -o "$object"
        echo
    } | tee -a "$LOG"
    "$CXX" "${COMMON_FLAGS[@]}" -c "$source" -o "$object" 2>&1 | tee -a "$LOG"
    file "$object" | tee -a "$LOG"
    otool -hv "$object" | tee -a "$LOG"
}

compile_one "$GENERIC/AppleI386CPU.cpp" "$OUT/AppleI386CPU.o"
compile_one "$GENERIC/AppleI386PlatformExpert.cpp" "$OUT/AppleI386PlatformExpert.o"

cp "$GENERIC/Info.plist" "$OUT/AppleI386GenericPlatform-Info.plist"
cp "$GENERIC/AppleI386PlatformExpert.h" "$OUT/"
cp "$GENERIC/AppleI386CPU.h" "$OUT/"
cp "$APIC/PICShared.h" "$OUT/"
{
    echo "RESULT: both x86_64 source files compiled against the pinned XNU 11417.121.6 SDK."
    echo "This is a compile-only probe. It does not link or package a KEXT,"
    echo "prove runtime ABI compatibility, provide full ACPI/AML support,"
    echo "or establish that IOPanicPlatform will be avoided at runtime."
    echo "The implementation initializes the boot CPU and creates generic"
    echo "platform/PCI/interrupt nubs; it is not the full PDACPIPlatformExpert."
} | tee -a "$LOG"

echo "Compile-only platform probe completed."
echo "Objects: $OUT"
echo "Log: $LOG"
