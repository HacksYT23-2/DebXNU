#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/debxnu-macho.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

python3 "$ROOT/tools/make-test-macho.py" "$TMP/valid.macho"
python3 "$ROOT/tools/inspect-macho.py" "$TMP/valid.macho"

for mode in --invalid-arch --invalid-segment --invalid-vmsize --invalid-nsects --invalid-vm-overflow --invalid-cmdsize --invalid-entry --invalid-thread-state; do
    python3 "$ROOT/tools/make-test-macho.py" "$TMP/bad.macho" "$mode"
    if python3 "$ROOT/tools/inspect-macho.py" "$TMP/bad.macho"; then
        echo "Inspector incorrectly accepted fixture $mode" >&2
        exit 1
    fi
done

echo "Mach-O inspector accepted the valid fixture and rejected all malformed fixtures."
