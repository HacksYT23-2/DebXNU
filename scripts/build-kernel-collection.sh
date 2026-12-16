#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIN="05e5ed6a42533cfc4330559484e74b6dedeae51e"
REPO_URL="https://github.com/PureDarwin/kc-tools.git"
SRC="$ROOT/build/third_party/puredarwin-kc-tools"
BUILD="$ROOT/build/puredarwin-kc-tools"
OUT="$ROOT/build/kernel-collection"
KC_BUILDER="${KC_BUILDER:-$ROOT/build/kc-tools/kc-builder}"
XNU_KERNEL="${XNU_KERNEL:-}"
EXPECT_BASE="${XNU_EXPECT_LOW32_BASE:-0x900000}"
MAX_END="${XNU_MAX_LOW32_END:-0x2800000}"
BOOT_KEXT_ROOT="${BOOT_KEXT_ROOT:-}"
INCLUDE_HP_I2C_PROBE="${INCLUDE_HP_I2C_PROBE:-0}"

[[ -s "$XNU_KERNEL" ]] || {
    echo "Set XNU_KERNEL to the pinned kernel.development artifact." >&2
    exit 2
}
[[ -s "$KC_BUILDER" ]] || {
    echo "kc-builder not found or not executable: $KC_BUILDER" >&2
    echo "Run: make build-puredarwin-kc-tools" >&2
    exit 2
}
chmod +x "$KC_BUILDER"

if [[ "$INCLUDE_HP_I2C_PROBE" == "1" && -z "$BOOT_KEXT_ROOT" ]]; then
    echo "INCLUDE_HP_I2C_PROBE=1 requires BOOT_KEXT_ROOT." >&2
    exit 2
fi
if [[ "$INCLUDE_HP_I2C_PROBE" != "0" && "$INCLUDE_HP_I2C_PROBE" != "1" ]]; then
    echo "INCLUDE_HP_I2C_PROBE must be 0 or 1." >&2
    exit 2
fi

python3 "$ROOT/tools/inspect-macho.py" "$XNU_KERNEL"
mkdir -p "$OUT"
rm -f "$OUT/kernel" "$OUT/kc-builder.log"

KC_ARGS=(-kernel "$XNU_KERNEL")
VALIDATION_ARGS=(--expect-low32-base "$EXPECT_BASE" --max-low32-end "$MAX_END")
COLLECTION_KIND="kernel-only MH_FILESET bring-up collection"
KEXT_HASHES=()

if [[ -n "$BOOT_KEXT_ROOT" ]]; then
    required_bundles=(
        "$BOOT_KEXT_ROOT/IOACPIFamily.kext"
        "$BOOT_KEXT_ROOT/AppleAPIC.kext"
        "$BOOT_KEXT_ROOT/AppleI386GenericPlatform.kext"
    )
    for bundle in "${required_bundles[@]}"; do
        executable="$bundle/Contents/MacOS/$(basename "$bundle" .kext)"
        [[ -s "$bundle/Contents/Info.plist" && -s "$executable" ]] || {
            echo "Required boot KEXT bundle is incomplete: $bundle" >&2
            exit 2
        }
        file "$executable"
        # Validate the Mach-O header itself. GNU/BSD `file` output is
        # human-oriented and may insert the architecture name between
        # "64-bit" and "bundle" (for example, "Mach-O 64-bit x86_64 bundle").
        # The pinned kc-builder specifically needs MH_BUNDLE (0x8), not
        # MH_KEXT_BUNDLE (0xB).
        python3 "$ROOT/tools/inspect-macho-bundle.py" "$executable"
        KC_ARGS+=(-kext "$bundle")
        KEXT_HASHES+=("$bundle SHA256: $(sha256sum "$executable" | awk '{print $1}')")
    done

    required_kpi=(
        "$BOOT_KEXT_ROOT/KPI/com.apple.kpi.iokit.kext"
        "$BOOT_KEXT_ROOT/KPI/com.apple.kpi.libkern.kext"
        "$BOOT_KEXT_ROOT/KPI/com.apple.kpi.private.kext"
        "$BOOT_KEXT_ROOT/KPI/com.apple.kpi.unsupported.kext"
    )
    for bundle in "${required_kpi[@]}"; do
        [[ -s "$bundle/Contents/Info.plist" ]] || {
            echo "Required codeless KPI metadata bundle is missing: $bundle" >&2
            exit 2
        }
        KC_ARGS+=(-codeless "$bundle")
    done

    if [[ "$INCLUDE_HP_I2C_PROBE" == "1" ]]; then
        optional_hp_probes=(
            DebXNUIntelLPSSProbe
            DebXNUHPACPIResourceProbe
        )
        for name in "${optional_hp_probes[@]}"; do
            bundle="$BOOT_KEXT_ROOT/$name.kext"
            executable="$bundle/Contents/MacOS/$name"
            [[ -s "$bundle/Contents/Info.plist" && -s "$executable" ]] || {
                echo "Optional HP probe bundle is incomplete: $bundle" >&2
                exit 2
            }
            python3 "$ROOT/tools/inspect-macho-bundle.py" "$executable"
            KC_ARGS+=(-kext "$bundle")
            KEXT_HASHES+=("$bundle SHA256: $(sha256sum "$executable" | cut -d " " -f1)")
        done
        COLLECTION_KIND="XNU 11417 boot MH_FILESET with base platform KEXTs and optional HP LPSS/ACPI probes"
    else
        COLLECTION_KIND="XNU 11417 boot MH_FILESET with IOACPIFamily, AppleAPIC and AppleI386GenericPlatform"
    fi
    VALIDATION_ARGS+=(--require-boot-kexts)
fi

echo "Building $COLLECTION_KIND."
echo "XNU input: $XNU_KERNEL"
echo "kc-builder: $KC_BUILDER"
echo "Expected low 32-bit alias base: $EXPECT_BASE"
if [[ -n "$BOOT_KEXT_ROOT" ]]; then
    echo "Boot KEXT input: $BOOT_KEXT_ROOT"
    echo "Optional HP LPSS/ACPI probes included: $INCLUDE_HP_I2C_PROBE"
else
    echo "No boot-time KEXTs requested; producing a kernel-only diagnostic collection."
fi

"$KC_BUILDER" "${KC_ARGS[@]}" -o "$OUT/kernel" 2>&1 | tee "$OUT/kc-builder.log"
if grep -Fq "x86_64 MH_KEXT_BUNDLE relocations not applied" "$OUT/kc-builder.log"; then
    echo "kc-builder reported unhandled x86_64 MH_KEXT_BUNDLE relocations; refusing this collection." >&2
    exit 1
fi
if grep -Fq "UNRESOLVED:" "$OUT/kc-builder.log"; then
    echo "kc-builder reported unresolved kernel/KEXT symbols; refusing this collection." >&2
    grep -F "UNRESOLVED:" "$OUT/kc-builder.log" >&2 || true
    exit 1
fi
[[ -s "$OUT/kernel" ]] || {
    echo "kc-builder did not produce a collection." >&2
    exit 1
}

python3 "$ROOT/tools/inspect-kernel-collection.py" "${VALIDATION_ARGS[@]}" "$OUT/kernel"

KERNEL_SHA="$(sha256sum "$XNU_KERNEL" | awk '{print $1}')"
KC_SHA="$(sha256sum "$OUT/kernel" | awk '{print $1}')"
printf '%s\n' \
    "XNU input: $XNU_KERNEL" \
    "XNU SHA256: $KERNEL_SHA" \
    "kc-tools commit: $PIN" \
    "KC type: $COLLECTION_KIND" \
    "KC SHA256: $KC_SHA" \
    "Expected low 32-bit alias base: $EXPECT_BASE" \
    > "$OUT/SOURCE_REVISION.txt"
if [[ -n "$BOOT_KEXT_ROOT" ]]; then
    printf '%s\n' "${KEXT_HASHES[@]}" >> "$OUT/SOURCE_REVISION.txt"
    echo "Boot KEXT filesets and codeless KPI records were requested."
fi

echo "Kernel collection built and structurally validated: $OUT/kernel"
echo "SHA256: $KC_SHA"
