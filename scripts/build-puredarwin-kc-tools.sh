#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIN="05e5ed6a42533cfc4330559484e74b6dedeae51e"
REPO_URL="https://github.com/PureDarwin/kc-tools.git"
SRC="$ROOT/build/third_party/puredarwin-kc-tools"
BUILD="$ROOT/build/puredarwin-kc-tools"
OUT="$ROOT/build/kc-tools"
CMAKE_BIN="${CMAKE:-cmake}"
JOBS="${BUILD_JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"

for tool in git "$CMAKE_BIN" gcc install sha256sum file; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "Missing required build tool: $tool" >&2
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
[[ "$origin" == "$REPO_URL" ]] || {
    echo "Unexpected kc-tools upstream URL: $origin" >&2
    exit 2
}

git -C "$SRC" fetch --depth 1 origin "$PIN"
git -C "$SRC" -c advice.detachedHead=false checkout --force --detach FETCH_HEAD
actual="$(git -C "$SRC" rev-parse HEAD)"
[[ "$actual" == "$PIN" ]] || {
    echo "kc-tools pin mismatch: expected $PIN, got $actual" >&2
    exit 2
}

"$CMAKE_BIN" -S "$SRC" -B "$BUILD" -DCMAKE_BUILD_TYPE=Release
"$CMAKE_BIN" --build "$BUILD" --parallel "$JOBS"

BUILDER="$BUILD/kc-builder"
[[ -s "$BUILDER" ]] || {
    echo "kc-builder binary was not produced: $BUILDER" >&2
    exit 1
}

install -m 0755 "$BUILDER" "$OUT/kc-builder"
install -m 0644 "$SRC/LICENSE" "$OUT/THIRD_PARTY_LICENSE"
printf '%s\n' \
    "Project: PureDarwin/kc-tools" \
    "Commit: $PIN" \
    "License: BSD-3-Clause; see THIRD_PARTY_LICENSE" \
    "Tool: kc-builder" \
    "Integration status: kernel-collection builder candidate" \
    > "$OUT/SOURCE_REVISION.txt"

file "$OUT/kc-builder"
sha256sum "$OUT/kc-builder"
echo "Built pinned kc-builder: $OUT/kc-builder"
