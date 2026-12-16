#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XNU_DIR="${XNU_DIR:-$ROOT/third_party/xnu}"
APPLE_SRC_ROOT="${XNU_KEXT_SRC_DIR:-$ROOT/build/third_party/apple-oss-kexts}"
PUREDARWIN_MANIFEST="${PUREDARWIN_PLATFORM_MANIFEST:-$ROOT/config/puredarwin-platform-sources.tsv}"
PUREDARWIN_WORK="${PUREDARWIN_PLATFORM_WORK_DIR:-$ROOT/build/platform-expert-probe}"
PUREDARWIN_DIR="$PUREDARWIN_WORK/PureDarwin"
OUT="${BOOT_KEXT_OUT:-$ROOT/build/boot-kexts}"
WORK="$ROOT/build/boot-kext-work"
SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
EXPECTED_XNU_REVISION="a1e26a70f38d1d7daa7b49b258e2f8538ad81650"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "Boot KEXT bundle construction requires macOS and Xcode." >&2
    exit 2
}
for tool in git xcrun file otool plutil python3; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Required tool not found: $tool" >&2
        exit 2
    }
done
[[ -d "$XNU_DIR/.git" ]] || { echo "Run make fetch-xnu first." >&2; exit 2; }
[[ -f "$PUREDARWIN_MANIFEST" ]] || { echo "Missing source manifest: $PUREDARWIN_MANIFEST" >&2; exit 2; }
[[ -d "$APPLE_SRC_ROOT/IOACPIFamily/.git" ]] || {
    echo "Run scripts/fetch-xnu-kext-sources.sh first." >&2
    exit 2
}

actual_xnu="$(git -C "$XNU_DIR" rev-parse HEAD)"
[[ "$actual_xnu" == "$EXPECTED_XNU_REVISION" ]] || {
    echo "Unexpected XNU revision: $actual_xnu" >&2
    echo "Expected: $EXPECTED_XNU_REVISION" >&2
    exit 2
}

IFS=$'\t' read -r PUREDARWIN_REPO PUREDARWIN_REVISION PUREDARWIN_ROLE < <(
    awk -F '\t' '!/^[[:space:]]*#/ && NF >= 3 { print; exit }' "$PUREDARWIN_MANIFEST"
)
[[ -n "${PUREDARWIN_REPO:-}" && -n "${PUREDARWIN_REVISION:-}" ]] || {
    echo "No PureDarwin source pin in $PUREDARWIN_MANIFEST" >&2
    exit 2
}

if [[ ! -d "$PUREDARWIN_DIR/.git" ]]; then
    mkdir -p "$PUREDARWIN_DIR"
    git -C "$PUREDARWIN_DIR" init -q
    git -C "$PUREDARWIN_DIR" remote add origin "https://github.com/$PUREDARWIN_REPO.git"
    git -C "$PUREDARWIN_DIR" sparse-checkout init --cone
    git -C "$PUREDARWIN_DIR" sparse-checkout set \
        src/Kernel/Extensions/AppleI386GenericPlatform \
        src/Kernel/Extensions/AppleAPIC \
        src/Kernel/Extensions/IOACPIFamily \
        src/Kernel/libkmod
fi
git -C "$PUREDARWIN_DIR" fetch --filter=blob:none --depth=1 origin "$PUREDARWIN_REVISION"
git -C "$PUREDARWIN_DIR" checkout --quiet --detach FETCH_HEAD
actual_puredarwin="$(git -C "$PUREDARWIN_DIR" rev-parse HEAD)"
[[ "$actual_puredarwin" == "$PUREDARWIN_REVISION" ]] || {
    echo "PureDarwin source pin mismatch: $actual_puredarwin" >&2
    exit 2
}

IOACPI="$APPLE_SRC_ROOT/IOACPIFamily"
APPLE_APIC="$APPLE_SRC_ROOT/AppleAPIC"
GENERIC="$PUREDARWIN_DIR/src/Kernel/Extensions/AppleI386GenericPlatform"
PD_APIC="$PUREDARWIN_DIR/src/Kernel/Extensions/AppleAPIC"
PD_LIBKMOD="$PUREDARWIN_DIR/src/Kernel/libkmod"
KERNEL_FW="$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A"
PUBLIC_HEADERS="$KERNEL_FW/Headers"
PRIVATE_HEADERS="$KERNEL_FW/PrivateHeaders"

for path in \
    "$IOACPI/IOACPIPlatformDevice.cpp" "$IOACPI/IOACPIPlatformExpert.cpp" "$IOACPI/Info-IOACPIFamily.plist" \
    "$APPLE_APIC/AppleAPIC.cpp" "$APPLE_APIC/Apple8259PIC.h" "$APPLE_APIC/Info-AppleAPIC.plist" \
    "$GENERIC/AppleI386CPU.cpp" "$GENERIC/AppleI386PlatformExpert.cpp" "$GENERIC/Info.plist" \
    "$PD_APIC/PICShared.h" "$PD_LIBKMOD/c_start.c" "$PD_LIBKMOD/c_stop.c" \
    "$PUBLIC_HEADERS" "$PRIVATE_HEADERS" "$SDKROOT/usr/local/include/kernel" \
    "$ROOT/drivers/intel-lpss/Info.plist" \
    "$ROOT/drivers/intel-lpss/DebXNUIntelLPSSProbe.cpp" \
    "$ROOT/drivers/i2c/designware/dw_i2c_readonly.h" \
    "$ROOT/drivers/i2c/designware/dw_i2c_readonly.c" \
    "$ROOT/drivers/acpi/Info-HPACPIResourceProbe.plist" \
    "$ROOT/drivers/acpi/DebXNUHPACPIResourceProbe.cpp" \
    "$ROOT/drivers/acpi/acpi_resource_parser.h" \
    "$ROOT/drivers/acpi/acpi_resource_parser.c"; do
    [[ -e "$path" ]] || {
        echo "Missing pinned source or XNU header path: $path" >&2
        echo "Ensure XNU SDK headers and pinned Apple OSS sources are prepared." >&2
        exit 2
    }
done

CC="$(xcrun --sdk macosx --find clang)"
CXX="$(xcrun --sdk macosx --find clang++)"
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK/objects" "$OUT"

# XNU 11417 does not ship the old IOACPIFamily public header overlay in the
# generic SDK. Stage the exact pinned Apple OSS headers at their expected
# IOKit/acpi include path rather than relying on whichever SDK is installed.
ACPI_HEADERS="$WORK/headers/IOKit/acpi"
mkdir -p "$ACPI_HEADERS"
cp "$IOACPI/IOACPIPlatformDevice.h" "$ACPI_HEADERS/"
cp "$IOACPI/IOACPIPlatformExpert.h" "$ACPI_HEADERS/"
cp "$IOACPI/IOACPIInlineIO.h" "$ACPI_HEADERS/"
cp "$IOACPI/IOACPITypes.h" "$ACPI_HEADERS/"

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
    -DXNU_PLATFORM_MacOSX=1
    -I"$SDKROOT/usr/local/include/kernel"
    -I"$PRIVATE_HEADERS"
    -I"$PUBLIC_HEADERS"
    -I"$SDKROOT/usr/local/include"
    -I"$WORK/headers"
    -I"$IOACPI"
    -I"$APPLE_APIC"
    -I"$GENERIC"
    -I"$PD_APIC"
    -I"$PUREDARWIN_DIR/src/Kernel/Extensions/IOACPIFamily/include"
)

compile_cxx() {
    local src="$1"
    local obj="$2"
    echo "CXX $src"
    "$CXX" "${COMMON_FLAGS[@]}" -c "$src" -o "$obj"
}
compile_c() {
    local src="$1"
    local obj="$2"
    echo "CC  $src"
    "$CC" "${COMMON_FLAGS[@]}" -c "$src" -o "$obj"
}

make_kmod_info() {
    local bundle_id="$1"
    local version="$2"
    local output="$3"
    cat > "$output" <<EOF
#include <mach/kmod.h>
extern kern_return_t _start(kmod_info_t *ki, void *data);
extern kern_return_t _stop(kmod_info_t *ki, void *data);
KMOD_EXPLICIT_DECL($bundle_id, "$version", _start, _stop)
__private_extern__ kmod_start_func_t *_realmain = 0;
__private_extern__ kmod_stop_func_t *_antimain = 0;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
EOF
}

make_bundle() {
    local bundle_name="$1"
    local bundle_id="$2"
    local version="$3"
    local plist_source="$4"
    shift 4
    local -a source_files=( "$@" )
    local object_dir="$WORK/objects/$bundle_name"
    local bundle="$OUT/$bundle_name.kext"
    local contents="$bundle/Contents"
    local binary="$contents/MacOS/$bundle_name"
    local -a objects=()

    mkdir -p "$object_dir" "$contents/MacOS"
    cp "$plist_source" "$contents/Info.plist"

    # The KMOD info symbol's identifier and version must match the bundle metadata.
    python3 - "$contents/Info.plist" "$bundle_id" "$version" <<'PY'
import plistlib, sys
path, bundle_id, version = sys.argv[1:]
with open(path, "rb") as stream:
    info = plistlib.load(stream)
if info.get("CFBundleIdentifier") != bundle_id:
    raise SystemExit(f"bundle identifier mismatch in {path}: {info.get('CFBundleIdentifier')!r}")
info["CFBundleVersion"] = version
with open(path, "wb") as stream:
    plistlib.dump(info, stream, fmt=plistlib.FMT_XML, sort_keys=False)
PY
    plutil -lint "$contents/Info.plist"

    local i=0
    for source in "${source_files[@]}"; do
        local object="$object_dir/source-$i.o"
        if [[ "$source" == *.cpp ]]; then
            compile_cxx "$source" "$object"
        else
            compile_c "$source" "$object"
        fi
        objects+=( "$object" )
        i=$((i + 1))
    done

    local info_c="$object_dir/kmod_info.c"
    local info_o="$object_dir/kmod_info.o"
    local start_o="$object_dir/kmod_start.o"
    local stop_o="$object_dir/kmod_stop.o"
    make_kmod_info "$bundle_id" "$version" "$info_c"
    compile_c "$info_c" "$info_o"
    compile_c "$PD_LIBKMOD/c_start.c" "$start_o"
    compile_c "$PD_LIBKMOD/c_stop.c" "$stop_o"

    echo "LINK $bundle_name (MH_BUNDLE)"
    "$CXX" -arch x86_64 -isysroot "$SDKROOT" -mmacosx-version-min=10.15 \
        -bundle -lSystem -Wl,-undefined,dynamic_lookup \
        "${objects[@]}" "$info_o" "$start_o" "$stop_o" -o "$binary"

    local header
    header="$(otool -hv "$binary")"
    printf '%s\n' "$header"
    if ! grep -Eq '[[:space:]]BUNDLE([[:space:]]|$)' <<<"$header"; then
        echo "$bundle_name did not link as MH_BUNDLE; KC builder cannot safely apply x86_64 KEXT relocations." >&2
        exit 1
    fi
    if grep -q 'KEXTBUNDLE' <<<"$header"; then
        echo "$bundle_name incorrectly linked as MH_KEXT_BUNDLE." >&2
        exit 1
    fi
    file "$binary"
    chmod 0755 "$binary"
}

echo "Building XNU 11417 boot KEXT sources as MH_BUNDLE for kc-builder."
echo "XNU revision: $actual_xnu"
echo "PureDarwin revision: $actual_puredarwin"
echo "IOACPIFamily revision: $(git -C "$IOACPI" rev-parse HEAD)"
echo "AppleAPIC revision: $(git -C "$APPLE_APIC" rev-parse HEAD)"
echo "SDKROOT: $SDKROOT"
echo

make_bundle IOACPIFamily com.apple.iokit.IOACPIFamily 1.3.0 \
    "$IOACPI/Info-IOACPIFamily.plist" \
    "$IOACPI/IOACPIPlatformDevice.cpp" \
    "$IOACPI/IOACPIPlatformExpert.cpp"

make_bundle AppleAPIC com.apple.driver.AppleAPIC 1.4 \
    "$APPLE_APIC/Info-AppleAPIC.plist" \
    "$APPLE_APIC/AppleAPIC.cpp"

make_bundle AppleI386GenericPlatform com.apple.kext.AppleI386GenericPlatform 1.0.0d1 \
    "$GENERIC/Info.plist" \
    "$GENERIC/AppleI386CPU.cpp" \
    "$GENERIC/AppleI386PlatformExpert.cpp"

# This diagnostic bundle matches only the HP Pavilion Intel LPSS I2C0 PCI ID.
# It is a read-only component probe: no reset, power-state, bus-master, or I2C
# transfer writes are performed. Collection inclusion remains opt-in.
make_bundle DebXNUIntelLPSSProbe org.debxnu.driver.IntelLPSSProbe 0.1.0 \
    "$ROOT/drivers/intel-lpss/Info.plist" \
    "$ROOT/drivers/intel-lpss/DebXNUIntelLPSSProbe.cpp" \
    "$ROOT/drivers/i2c/designware/dw_i2c_readonly.c"

# This opt-in ACPI probe evaluates only the ELAN0710 device _CRS method and
# parses the returned resource template; it does not access the I2C controller.
make_bundle DebXNUHPACPIResourceProbe org.debxnu.driver.HPACPIResourceProbe 0.1.0 \
    "$ROOT/drivers/acpi/Info-HPACPIResourceProbe.plist" \
    "$ROOT/drivers/acpi/DebXNUHPACPIResourceProbe.cpp" \
    "$ROOT/drivers/acpi/acpi_resource_parser.c"

# kc-builder's x86_64 collection path requires MH_BUNDLE relocations. Apple KPI
# pseudo-KEXTs are metadata-only dependency records; the kernel's actual symbol
# table remains the source of executable KPI symbols and is checked during KC
# linking. Versions here are the minimums demanded by these three boot bundles.
python3 - "$OUT/KPI" <<'PY'
import plistlib, sys
from pathlib import Path
root = Path(sys.argv[1])
versions = {
    "com.apple.kpi.iokit": "8.7.2",
    "com.apple.kpi.libkern": "8.7.2",
    "com.apple.kpi.private": "8.0.0b1",
    "com.apple.kpi.unsupported": "8.0.0b1",
}
for identifier, version in versions.items():
    bundle = root / (identifier + ".kext")
    contents = bundle / "Contents"
    contents.mkdir(parents=True, exist_ok=True)
    info = {
        "CFBundleDevelopmentRegion": "English",
        "CFBundleIdentifier": identifier,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": identifier,
        "CFBundlePackageType": "KEXT",
        "CFBundleShortVersionString": version,
        "CFBundleVersion": version,
        "IOKitPersonalities": {},
        "OSBundleRequired": "Root",
    }
    with open(contents / "Info.plist", "wb") as stream:
        plistlib.dump(info, stream, fmt=plistlib.FMT_XML, sort_keys=False)
PY

for plist in "$OUT"/KPI/*.kext/Contents/Info.plist; do
    plutil -lint "$plist"
done

{
    echo "DebXNU x86_64 XNU 11417 boot KEXT bundle set"
    echo "XNU revision: $actual_xnu"
    echo "PureDarwin source revision: $actual_puredarwin"
    echo "IOACPIFamily revision: $(git -C "$IOACPI" rev-parse HEAD)"
    echo "AppleAPIC revision: $(git -C "$APPLE_APIC" rev-parse HEAD)"
    echo "KEXT file type: MH_BUNDLE (required by pinned kc-builder x86_64 relocation path)"
    echo "Platform expert: AppleI386GenericPlatform from PureDarwin source"
    echo "HP Pavilion I2C probe: optional, read-only PCI 8086:a368 DesignWare component probe"
    echo "Scope: generic x86 platform expert; not full AML/ACPI device enumeration"
    echo "KPI pseudo-KEXTs: metadata-only dependency records; symbols are resolved against the XNU kernel image"
    echo
    for bundle in "$OUT"/*.kext; do
        binary="$bundle/Contents/MacOS/$(basename "$bundle" .kext)"
        echo "$(basename "$bundle") SHA256: $(shasum -a 256 "$binary" | awk '{print $1}')"
    done
} > "$OUT/SOURCE_REVISION.txt"

echo
echo "Boot KEXT bundle set completed: $OUT"
find "$OUT" -maxdepth 4 -type f -print | sort
