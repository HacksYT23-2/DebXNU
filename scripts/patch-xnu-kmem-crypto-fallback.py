#!/usr/bin/env python3
"""Apply exact-context, idempotent QEMU-only XNU kmem fallback edits."""

from __future__ import annotations

import sys
from pathlib import Path

FLAG = "static boolean_t kmem_crypto_fallback_enabled = FALSE;"
ENTRY_GUARD = 'PE_parse_boot_argn("debxnu_no_corecrypto"'
OLD_BRANCH = "if (__improbable(startup_phase < STARTUP_SUB_EARLY_BOOT)) {"
NEW_BRANCH = (
    "if (kmem_crypto_fallback_enabled) {\n"
    "\t\tslot_idx = kmem_debxnu_random16((uint16_t)num_slots - 1);\n"
    "\t} else if (__improbable(startup_phase < STARTUP_SUB_EARLY_BOOT)) {"
)
FUNC_ANCHOR = "\nstatic uint32_t\nkmem_get_nth_free_slot("
FUNC_MARKER = "static uint16_t\nkmem_debxnu_random16("
FUNC_TEXT = """\n/*
 * Resident QEMU-only fallback for kmem slot selection when the external
 * corecrypto provider KEXT is absent. This must remain mapped after lockdown.
 * It uses XNU's built-in early_random() interface; it is not a replacement
 * for the system corecrypto provider or a production crypto implementation.
 */
static uint16_t
kmem_debxnu_random16(uint16_t upper_limit)
{
\tstatic uint64_t random_entropy;
\tassert(upper_limit < UINT16_MAX);
\tif (random_entropy == 0) {
\t\trandom_entropy = early_random();
\t}
\tuint32_t result = random_entropy & UINT32_MAX;
\trandom_entropy >>= 32;
\treturn (uint16_t)(result % (upper_limit + 1));
}
"""


def main() -> int:
    if len(sys.argv) != 2:
        print(f"Usage: {Path(sys.argv[0]).name} /path/to/xnu", file=sys.stderr)
        return 2

    src = Path(sys.argv[1]).resolve() / "osfmk/vm/vm_kern.c"
    if not src.is_file():
        print(f"XNU source file not found: {src}", file=sys.stderr)
        return 2

    text = src.read_text(encoding="utf-8")
    if FLAG not in text or ENTRY_GUARD not in text:
        print("The first kmem fallback patch is missing; refusing partial edits.", file=sys.stderr)
        return 2

    func_count = text.count(FUNC_MARKER)
    branch_count = text.count(NEW_BRANCH)
    old_count = text.count(OLD_BRANCH)

    if func_count == 1 and branch_count == 1 and old_count == 1:
        print("Resident DebXNU kmem fallback is already applied.")
        return 0

    if func_count != 0 or branch_count != 0 or old_count != 1:
        print(
            "Unexpected kmem source context; refusing patch "
            f"(helper={func_count}, new_branch={branch_count}, old_branch={old_count}).",
            file=sys.stderr,
        )
        return 2

    if text.count(FUNC_ANCHOR) != 1:
        print("Expected exactly one kmem_get_nth_free_slot insertion point.", file=sys.stderr)
        return 2

    updated = text.replace(FUNC_ANCHOR, FUNC_TEXT + FUNC_ANCHOR[1:], 1)
    updated = updated.replace(OLD_BRANCH, NEW_BRANCH, 1)

    if updated.count(FUNC_MARKER) != 1 or updated.count(NEW_BRANCH) != 1:
        print("Post-patch verification failed.", file=sys.stderr)
        return 1

    src.write_text(updated, encoding="utf-8")
    print("Applied resident, QEMU-only DebXNU kmem fallback.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
