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

[[ -s "$XNU_KERNEL" ]] || {
    echo "Set XNU_KERNEL to the pinned kernel.development artifact." >&2
    exit 2
}
[[ -x "$KC_BUILDER" ]] || {
    echo "kc-builder not found or not executable: $KC_BUILDER" >&2
    echo "Run: make build-puredarwin-kc-tools" >&2
    exit 2
}
chmod +x "$KC_BUILDER"

python3 "$ROOT/tools/inspect-macho.py" "$XNU_KERNEL"
mkdir -p "$OUT"
rm -f "$OUT/kernel" "$OUT/kc-builder.log"

echo "Building a kernel-only MH_FILESET bring-up collection."
echo "XNU input: $XNU_KERNEL"
echo "kc-builder: $KC_BUILDER"
echo "Expected low 32-bit alias base: $EXPECT_BASE"
echo "No boot-time kexts are linked at this milestone."

"$KC_BUILDER" -kernel "$XNU_KERNEL" -o "$OUT/kernel" 2>&1 | tee "$OUT/kc-builder.log"
[[ -s "$OUT/kernel" ]] || {
    echo "kc-builder did not produce a collection." >&2
    exit 1
}

python3 "$ROOT/tools/inspect-kernel-collection.py" \
    --expect-low32-base "$EXPECT_BASE" \
    --max-low32-end "$MAX_END" \
    --require-kernel-only \
    "$OUT/kernel"

KERNEL_SHA="$(sha256sum "$XNU_KERNEL" | awk '{print $1}')"
KC_SHA="$(sha256sum "$OUT/kernel" | awk '{print $1}')"
printf '%s\n' \
    "XNU input: $XNU_KERNEL" \
    "XNU SHA256: $KERNEL_SHA" \
    "kc-tools commit: $PIN" \
    "KC type: kernel-only MH_FILESET; no boot-time kexts linked" \
    "KC SHA256: $KC_SHA" \
    "Expected low 32-bit alias base: $EXPECT_BASE" \
    > "$OUT/SOURCE_REVISION.txt"

echo "Kernel-only collection built and validated: $OUT/kernel"
echo "SHA256: $KC_SHA"
