#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XNU_DIR="${1:-$ROOT/third_party/xnu}"
PATCH_FILE="$ROOT/patches/xnu/availability-helper-override.patch"
SCRIPT="$XNU_DIR/bsd/sys/make_symbol_aliasing.sh"

[[ -f "$SCRIPT" ]] || { echo "XNU source not found at $XNU_DIR; run make fetch-xnu." >&2; exit 2; }
command -v patch >/dev/null || { echo "The patch utility is required." >&2; exit 2; }

if grep -Fq 'XNU_AVAILABILITY_PL:-' "$SCRIPT"; then
	echo "XNU availability helper override is already prepared."
else
	patch --batch --forward -p1 -d "$XNU_DIR" < "$PATCH_FILE"
fi
