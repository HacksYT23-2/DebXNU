#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIN="8295cd89c184785896d007d0554b398d22d8e32f"
REPO_URL="https://github.com/PureDarwin/xnu-loader.git"
SRC="${ROOT}/build/third_party/puredarwin-xnu-loader"
BUILD="${ROOT}/build/puredarwin-xnu-loader"
OUT="${ROOT}/build/xnu-loader"
DEBXNU_PATCH="${ROOT}/patches/puredarwin-xnu-loader/0001-debxnu-reclaimable-kernel-destination.patch"
GNU_EFI_DIR="${GNU_EFI_DIR:-/usr}"
CMAKE_BIN="${CMAKE:-cmake}"
JOBS="${BUILD_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

for tool in git "${CMAKE_BIN}" gcc ld objcopy install sha256sum file python3; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required build tool: $tool" >&2
        exit 2
    }
done

for path in \
    "$GNU_EFI_DIR/include/efi/efi.h" \
    "$GNU_EFI_DIR/lib/elf_x86_64_efi.lds" \
    "$GNU_EFI_DIR/lib/crt0-efi-x86_64.o" \
    "$GNU_EFI_DIR/lib/libefi.a" \
    "$GNU_EFI_DIR/lib/libgnuefi.a"; do
    [[ -f "$path" ]] || {
        echo "GNU-EFI file not found: $path" >&2
        echo "Install the gnu-efi development package or set GNU_EFI_DIR." >&2
        exit 2
    }
done

mkdir -p "$(dirname "$SRC")" "$BUILD" "$OUT"

if [[ ! -d "$SRC/.git" ]]; then
    if [[ -e "$SRC" ]]; then
        echo "Refusing to overwrite non-Git source directory: $SRC" >&2
        exit 2
    fi
    git init "$SRC"
    git -C "$SRC" remote add origin "$REPO_URL"
fi

origin="$(git -C "$SRC" remote get-url origin)"
if [[ "$origin" != "$REPO_URL" ]]; then
    echo "Unexpected upstream URL in $SRC: $origin" >&2
    exit 2
fi

git -C "$SRC" fetch --depth 1 origin "$PIN"
git -C "$SRC" -c advice.detachedHead=false checkout --force --detach FETCH_HEAD
actual="$(git -C "$SRC" rev-parse HEAD)"
[[ "$actual" == "$PIN" ]] || {
    echo "Pinned source mismatch: expected $PIN, got $actual" >&2
    exit 2
}

[[ -s "$DEBXNU_PATCH" ]] || {
    echo "Debxnu integration patch is missing: $DEBXNU_PATCH" >&2
    exit 2
}
git -C "$SRC" apply --check "$DEBXNU_PATCH"
git -C "$SRC" apply "$DEBXNU_PATCH"
python3 "$ROOT/scripts/patch-puredarwin-xnu-loader.py" "$SRC"
git -C "$SRC" diff --check
echo "Applied Debxnu memory-map guard and exact low-alias handoff substitutions."
git -C "$SRC" diff --stat

"$CMAKE_BIN" -S "$SRC" -B "$BUILD" \
    -DCMAKE_BUILD_TYPE=Release \
    -DGNU_EFI_DIR="$GNU_EFI_DIR" \
    -DARCH=x86_64

"$CMAKE_BIN" --build "$BUILD" --parallel "$JOBS"

EFI_IMAGE="$BUILD/xnu-loader.efi"
[[ -s "$EFI_IMAGE" ]] || {
    echo "Candidate EFI image was not produced: $EFI_IMAGE" >&2
    exit 1
}

install -m 0644 "$EFI_IMAGE" "$OUT/BOOTX64.EFI"
install -m 0644 "$SRC/LICENSE" "$OUT/THIRD_PARTY_LICENSE"
printf '%s\n' \
    "Project: PureDarwin/xnu-loader" \
    "Commit: $PIN" \
    "License: BSD-3-Clause; see THIRD_PARTY_LICENSE" \
    "Architecture: x86_64 UEFI" \
    "Integration status: candidate loader; not yet validated as a Debxnu boot" \
    > "$OUT/SOURCE_REVISION.txt"

file "$OUT/BOOTX64.EFI"
sha256sum "$OUT/BOOTX64.EFI"
echo "Built pinned PureDarwin XNU loader candidate: $OUT/BOOTX64.EFI"
