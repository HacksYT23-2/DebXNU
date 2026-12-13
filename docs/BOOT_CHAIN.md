# Boot chain status and design

## Current status

**The repository has an early UEFI application, but no XNU loader or bootable
XNU image.** It checks GOP and the UEFI memory map, statically checks the pinned
XNU x86 boot_args size/revision, and validates Mach-O load-command,
section-table, segment, and LC_UNIXTHREAD entry-point bounds for an optional
kernel file. It returns to firmware without loading or starting the kernel.
A successful upstream XNU build does not provide a complete PC boot chain,
root filesystem, userspace, drivers, or installer.

## Pinned XNU x86_64 entry contract

The boot handoff must follow the exact pinned XNU revision, not a generic
64-bit EFI function-call convention. In
osfmk/x86_64/start.s at the pinned XNU commit, _start and pstart share an entry
address and the initial BSP code is assembled in 32-bit mode. The source
documents the entry environment as 32-bit protected mode, paging disabled,
with flat 32-bit code/data/stack segments. The incoming EAX register carries
the address of the kernel boot structure; the entry code saves it in EDI,
selects the low interrupt stack, sets up segmentation, and rebases the
kernel's built-in BootPML4 / BootPDPT structures. It then enables PAE, long
mode and NX, loads CR3, enables paging, and far-jumps into the kernel's
64-bit startup path before calling _vstart.

Consequences for Debxnu:

- Do not call the XNU entry point directly from 64-bit UEFI C code.
- The loader needs a tested 64-bit-to-32-bit protected-mode trampoline with
  paging disabled and valid flat segment descriptors at the handoff.
- The boot-argument address passed in EAX must be representable in 32 bits.
  The pinned x86 boot_args definition also stores MemoryMap, deviceTreeP,
  kaddr, and ksize as 32-bit physical addresses; these referenced structures
  and ranges therefore need suitable low-memory placement and checked bounds.
- Kernel segments, their relative placement, the built-in bootstrap page
  tables, and any required relocation/slide must agree. Merely copying each
  Mach-O segment to an arbitrary allocation is not enough.
- ExitBootServices, the final memory map, boot arguments, device tree,
  runtime-service data and all reserved memory must be prepared before the
  trampoline transfers control.

### QEMU entry-contract probe

make test-xnu-entry builds a small 32-bit assembly probe and boots it using
QEMU's built-in Multiboot v1 test loader. The probe validates protected mode,
paging-off and long-mode-inactive state, interrupts disabled, flat ring-0
32-bit GDT descriptors, and the EAX boot-structure pointer convention using
a revision-0/version-2 boot_args sentinel below 4 GiB. The CI run retains the
probe ELF metadata and QEMU debugcon log.

This test does not test a UEFI-to-32-bit transition, does not load or enter
XNU, and does not create complete boot arguments. Multiboot is used only to
produce a known test environment; XNU itself is not a generic Multiboot kernel.
A separate, independently tested EFI transition stage and actual kernel memory
layout are still required.

The current artifact inspector can validate the Mach-O LC_UNIXTHREAD x86_64
RIP and prove that it lies inside file-backed segment data. The previously
inspected kernel.development artifact reports RIP 0xffffff8000100000, inside
its file-backed __HIB segment. This is only an image-structure check: it does
not prove that this artifact has all required kernel-collection contents or
that the handoff structures are complete.

The relevant ABI definition is
pexpert/pexpert/i386/boot.h at the pinned XNU commit. For this revision,
the project compile-time checks the 4096-byte x86 boot_args structure,
revision 0, version 2. Keep those checks tied to the pinned XNU commit when
changing the source revision.

## Required engineering work

- Select and document a specific XNU source revision and platform configuration.
- Determine the supported x86_64 boot protocol and required boot structures.
- [x] Check the pinned x86 boot_args ABI and parse an x86_64 Mach-O fixture.
- [x] Validate Mach-O segment size, section-table, address-range, and file-range bounds.
- [x] Validate the x86_64 LC_UNIXTHREAD entry point against file-backed segment ranges.
- [x] Add a QEMU test of the documented 32-bit protected-mode entry preconditions.
- [ ] Inspect a real pinned XNU artifact and record its complete image/collection requirements.
- [ ] Implement and test the actual 64-bit UEFI-to-32-bit protected-mode transition.
- Implement/adapt a UEFI loader that can load the appropriate XNU kernel image,
  device tree/platform data, boot arguments, and required extensions.
- Build a compatible kernel collection/cache and platform driver set.
- Provide a root filesystem containing a Darwin-compatible userspace.
- Add serial logging, panic capture, recovery boot entry, and verified rollback.
- Validate first in an emulator; only then use a spare physical disk.

GRUB is not assumed to be a compatible XNU loader. Do not add a GRUB
multiboot entry for XNU: XNU is not a generic Multiboot kernel.
