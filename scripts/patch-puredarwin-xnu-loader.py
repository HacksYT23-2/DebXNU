#!/usr/bin/env python3
"""Apply exact, count-checked DebXNU substitutions to the pinned XNU loader."""
from __future__ import annotations

import sys
from pathlib import Path


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text(encoding="utf-8")
    count = text.count(old)
    if count != 1:
        raise SystemExit(
            f"{path}: expected exactly one target for patch, found {count}: {old!r}"
        )
    path.write_text(text.replace(old, new, 1), encoding="utf-8")


def main() -> int:
    if len(sys.argv) != 2:
        print(f"Usage: {Path(sys.argv[0]).name} /path/to/xnu-loader-source", file=sys.stderr)
        return 2
    root = Path(sys.argv[1]).resolve()
    main_c = root / "src/main.c"
    boot_c = root / "src/boot.c"
    if not main_c.is_file() or not boot_c.is_file():
        print(f"Not a PureDarwin xnu-loader source tree: {root}", file=sys.stderr)
        return 2

    replace_once(
        main_c,
        "    UINT64 handoff_phys_real = 0x100000ULL + ctx.kslide;",
        "    UINT64 handoff_phys_real = (UINT64)(UINT32)load_result.lowest_vmaddr + ctx.kslide;",
    )
    replace_once(
        main_c,
        "  UINT64 phys_real  = 0x100000ULL + ctx.kslide;",
        "  UINT64 phys_real  = (UINT64)(UINT32)load_result.lowest_vmaddr + ctx.kslide;",
    )
    replace_once(
        main_c,
        """  /* Copy staged kernel image to its SLID physical base (0x100000 + kslide).
   * boot.efi physically relocates the whole image: each segment goes to
   * (vmaddr + kslide) & 0x3FFFFFFF, and the local relocs (base = __HIB) patch
   * every absolute reference by += kslide -- including pstart's own immediates
   * (mov cr3, 0x106000 -> 0x506000; ljmp 0x10105c -> 0x50105c) so the
   * bootstrap runs correctly at the slid physical location.
   * XNU's i386_vm_init derives vm_kernel_slide = kaddr - 0x100000 and panics
   * ("inconsistent slide") unless it equals boot_args->kslide, so kaddr MUST
   * be the slid base too.
   * OVMF's memory (0x800000-0x1780000) is now reclaimed as conventional. */""",
        """  /* Static XNU SLIDE=4 has already shifted the linked addresses by 8 MiB.
   * Keep runtime kslide zero and place each segment at its low 32-bit link
   * alias; the segment layout must remain consistent with the linked image.
   * The memory-map preflight ran before ExitBootServices and rejects the
   * destination unless every byte is in reclaimable Boot Services or
   * Conventional memory. The final map still requires independent checking. */""",
    )
    replace_once(
        boot_c,
        "  args->kaddr = (UINT32)load_result->host_base;",
        "  args->kaddr = (UINT32)((UINT32)load_result->lowest_vmaddr + ctx->kslide);",
    )
    replace_once(
        boot_c,
        "      UINT64 kaddr    = 0x100000ULL + ctx->kslide;",
        "      UINT64 kaddr    = (UINT64)state->args->kaddr;",
    )

    print("Applied five exact DebXNU loader substitutions.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
