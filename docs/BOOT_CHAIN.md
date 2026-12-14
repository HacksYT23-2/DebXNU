# Boot chain status and design

## Current status

**The production boot path is not implemented and Debxnu is not bootable.** The repository has a UEFI diagnostic plus two tested entry-state probes. The development branch now contains a pinned PureDarwin x86_64 UEFI loader candidate, a pinned `kc-tools` kernel-collection builder, a kernel-only `MH_FILESET` inspector, and a QEMU pipeline. That pipeline is being validated against XNU built with static `SLIDE=4`; no real XNU handoff has yet been confirmed. See [PUREDARWIN_XNU_LOADER_EVALUATION.md](PUREDARWIN_XNU_LOADER_EVALUATION.md) and the detailed gate in [XNU_BOOT_HANDOFF_REQUIREMENTS.md](XNU_BOOT_HANDOFF_REQUIREMENTS.md). The diagnostic checks GOP and the UEFI memory map, statically checks the pinned XNU x86 `boot_args` size/revision, and validates Mach-O load-command, section-table, segment, and `LC_UNIXTHREAD` entry-point bounds for an optional kernel file. It returns to firmware without loading or starting the kernel.

Two isolated QEMU tests now pass in GitHub Actions run
[49104953631](https://github.com/HacksYT23-2/DebXNU/actions/runs/49104953631):

- `make test-xnu-entry` verifies a known Multiboot-supplied 32-bit protected-mode state and the expected `EAX` boot-structure register convention.
- `make test-uefi-transition` boots a separate UEFI app, exits Boot Services, transitions from long mode to legacy 32-bit protected mode with paging off, and checks a dummy entry point. Its captured debugcon output contains `DEBXNU_UEFI_LONGMODE_EXIT_PASS`.

Neither test loads XNU or constructs complete kernel boot arguments. A successful upstream XNU build and a successful transition-probe test are not equivalent to a bootable standalone OS.

## Pinned XNU x86_64 entry contract

The boot handoff must follow the exact pinned XNU revision, not a generic 64-bit EFI function-call convention. In `osfmk/x86_64/start.s` at the pinned XNU commit, `_start` and `pstart` share an entry address and the initial BSP code is assembled in 32-bit mode. The source documents the entry environment as 32-bit protected mode, paging disabled, with flat 32-bit code/data/stack segments. The incoming `eax` register carries the address of the kernel boot structure; the entry code saves it in `edi`, selects the low interrupt stack, sets up segmentation, and rebases the kernel's built-in `BootPML4` / `BootPDPT` structures. It then enables PAE, long mode and NX, loads CR3, enables paging, and far-jumps into the kernel's 64-bit startup path before calling `_vstart`.

The hardware transition probe follows the architecture-defined ordering: first enter a 32-bit compatibility code segment at CPL0, then turn off paging from identity-mapped code so `EFER.LMA` clears, and only then clear `EFER.LME`. Since this test leaves paging disabled for the dummy legacy entry, it does not install legacy paging structures or re-enable paging. See AMD's *AMD64 Architecture Programmer's Manual, Volume 2*, §14.7, [Leaving Long Mode](https://www.scs.stanford.edu/~zyedidia/docs/x86/amd-manual.pdf#page=537).

Consequences for Debxnu:

- Do not call the XNU entry point directly from 64-bit UEFI C code.
- The final loader needs a tested 64-bit-to-32-bit protected-mode transition with paging disabled and valid flat segment descriptors at handoff.
- The boot-argument address passed in `EAX` must be representable in 32 bits. The pinned x86 `boot_args` definition also stores `MemoryMap`, `deviceTreeP`, `kaddr`, and `ksize` as 32-bit physical addresses; these referenced structures and ranges therefore need suitable low-memory placement and checked bounds.
- Kernel segments, their relative placement, the built-in bootstrap page tables, and any required relocation/slide must agree. Merely copying each Mach-O segment to an arbitrary allocation is not enough.
- `ExitBootServices`, the final memory map, boot arguments, device tree, runtime-service data and all reserved memory must be prepared before the final trampoline transfers control.

## Fresh artifact analysis

The new pinned XNU DEVELOPMENT artifact has SHA-256
`5803cfd500574a6cf52d7c93d4aba2aef49ae66acea6b1abc20aa1c60f912680`, size
23,621,584 bytes, and an `LC_UNIXTHREAD` RIP of `0xffffff8000100000`. The
symbol table places `__start`/`pstart` at that address in `__HIB,__text`.
The first instructions disassembled as 32-bit code move `EAX` to `EDI`, set
`ESP=0x1ac000`, load the early GDT from `0x101040`, and reference
`BootPML4` at `0x105000` and `BootPDPT` at `0x106000`.

For this artifact, taking the low 32 bits of each non-empty segment `vmaddr`
produces non-overlapping candidate ranges ending at `0x017d8000` (below
24 MiB). These are an observed loader-layout hypothesis, not a verified
physical-load contract. The report records every segment and the relevant
symbols in [`XNU_ARTIFACT_ANALYSIS.md`](XNU_ARTIFACT_ANALYSIS.md). A real
loader must still verify alignment, relocation/slide, zero-fill rules, memory
map exclusions, kernel collection requirements, and the full boot protocol.

## QEMU test boundaries

The Multiboot probe checks the XNU entry preconditions in a controlled 32-bit
test environment. The UEFI transition probe uses its own temporary 4-level page
tables mapping the first 4 GiB identity, an in-image transition blob below
4 GiB, a low stack, and a small revision-0/version-2 ABI sentinel. It calls
`ExitBootServices` and then transfers to a dummy entry; it does not return to
firmware. The uploaded debugcon log for run 49104953631 records:

```
DEBXNU_UEFI_LONGMODE_EXIT_PASS: PE=1 PG=0 LMA=0 LME=0 IF=0; flat 32-bit CS/DS/ES/SS; EAX boot_args Revision=0 Version=2
```

This verifies the mode-transition and sentinel checks under that QEMU/OVMF
configuration only. It does **not** prove the transition will work on
arbitrary firmware, does not use a real XNU `boot_args`, and does not load or
enter the XNU kernel. The probe's page tables map the first 4 GiB with 2-MiB
identity pages as test scaffolding; the real loader must build its final map
from the firmware memory map and avoid reserved/MMIO regions and conflicts
with its kernel, boot arguments, device tree, stack, and page tables.

## Remaining work

- [x] Check the pinned x86 `boot_args` ABI and parse an x86_64 Mach-O fixture.
- [x] Validate Mach-O segment size, section-table, address-range, and file-range bounds.
- [x] Validate the x86_64 `LC_UNIXTHREAD` entry point against file-backed segment ranges.
- [x] Inspect the fresh XNU artifact and record observed segment/symbol layout.
- [x] Test the 32-bit protected-mode entry preconditions in QEMU.
- [x] Test a UEFI-to-legacy-protected-mode transition to a dummy entry in QEMU/OVMF.
- [ ] Build XNU with static `SLIDE=4` and verify its low 32-bit alias starts at `0x00900000`.
- [ ] Build a kernel-only `MH_FILESET` from the pinned XNU kernel and inspect its `com.apple.kernel` entry.
- [ ] Run the pinned UEFI loader with that collection in QEMU and capture the complete serial log.
- [ ] Verify actual XNU kernel-image/kernel-collection requirements and all segment relocation/loading rules.
- [ ] Construct complete XNU `boot_args`, memory map, and device tree.
- [ ] Implement the real Mach-O load and XNU handoff with reserved-memory checks.
- [ ] Boot XNU in QEMU and capture serial/panic diagnostics.
- [ ] Provide a Darwin-compatible userspace, init, libc, and shell.
- [ ] Only after emulator validation, test on a disposable spare disk with recovery media.

GRUB is not assumed to be a compatible XNU loader. Do not add a GRUB
`multiboot` entry for XNU: XNU is not a generic Multiboot kernel.
