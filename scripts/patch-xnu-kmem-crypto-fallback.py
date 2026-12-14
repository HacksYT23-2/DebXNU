#!/usr/bin/env python3
"""Apply the second, exact-context half of the QEMU-only XNU kmem fallback."""

from __future__ import annotations

import sys
from pathlib import Path


OLD = "if (__improbable(startup_phase < STARTUP_SUB_EARLY_BOOT)) {"
NEW = "if (__improbable(kmem_crypto_fallback_enabled || startup_phase < STARTUP_SUB_EARLY_BOOT)) {"
FLAG = "static boolean_t kmem_crypto_fallback_enabled = FALSE;"
ENTRY_GUARD = 'PE_parse_boot_argn("debxnu_no_corecrypto"'


def main() -> int:
    if len(sys.argv) != 2:
        print(f"Usage: {Path(sys.argv[0]).name} /path/to/xnu", file=sys.stderr)
        return 2

    xnu_root = Path(sys.argv[1]).resolve()
    source = xnu_root / "osfmk/vm/vm_kern.c"
    if not source.is_file():
        print(f"XNU source file not found: {source}", file=sys.stderr)
        return 2

    text = source.read_text(encoding="utf-8")
    if FLAG not in text or ENTRY_GUARD not in text:
        print("The first kmem fallback patch was not applied; refusing partial patch.", file=sys.stderr)
        return 2

    old_count = text.count(OLD)
    new_count = text.count(NEW)
    if new_count == 1 and old_count == 0:
        print("DebXNU kmem random-slot fallback condition is already applied.")
        return 0
    if old_count != 1 or new_count != 0:
        print(
            "Expected exactly one unmodified kmem_get_next_slot condition; "
            f"found old={old_count}, new={new_count}.",
            file=sys.stderr,
        )
        return 2

    source.write_text(text.replace(OLD, NEW, 1), encoding="utf-8")
    updated = source.read_text(encoding="utf-8")
    if updated.count(NEW) != 1 or OLD in updated:
        print("Post-patch verification failed.", file=sys.stderr)
        return 1

    print("Applied exact-context DebXNU kmem random-slot fallback condition.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
