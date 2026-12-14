# Developer tools

Host-side scripts live in `scripts/`. Future tools may include a kernel image
inspector, boot-argument generator, package metadata tools, and image assembler.


## XNU static low-alias inspector

`inspect-xnu-low-alias.py` reads the raw x86_64 XNU Mach-O segment table and verifies that the low 32-bit physical alias begins at the requested address and ends below the configured limit. The XNU CI job uses it to enforce static `SLIDE=4` (base `0x00900000`, below the 40 MiB boot-info reservation). It is a layout check, not a boot test.

## Kernel collection inspector

`inspect-kernel-collection.py` verifies the x86_64 `MH_FILESET` header, `MH_DYLIB_IN_CACHE`, kernel fileset entry, chained-fixups command, entry point, segment bounds, and low 32-bit alias. It can require the first bring-up image to be kernel-only.
