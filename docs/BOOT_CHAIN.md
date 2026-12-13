# Boot chain status and design

## Current status

**The repository has an early UEFI application, but no XNU loader or bootable
XNU image.** It checks GOP and the UEFI memory map, statically checks the pinned
XNU x86 `boot_args` size/revision, and validates Mach-O load-command, section-table, segment, and `LC_UNIXTHREAD`
entry-point bounds for an optional kernel file. It returns to firmware without loading or starting
the kernel. A successful upstream XNU build does not provide a complete PC boot
chain, root filesystem, userspace, drivers, or installer.

## Required engineering work

- Select and document a specific XNU source revision and platform configuration.
- Determine the supported x86_64 boot protocol and required boot structures.
- [x] Check the pinned x86 `boot_args` ABI and parse an x86_64 Mach-O fixture.
- [x] Validate Mach-O segment size, section-table, address-range, and file-range bounds.
- [x] Validate the x86_64 `LC_UNIXTHREAD` entry point against file-backed segment ranges.
- [ ] Inspect a real pinned XNU artifact and record its complete image/collection requirements.
- Implement/adapt a UEFI loader that can load the appropriate XNU kernel image,
  device tree/platform data, boot arguments, and required extensions.
- Build a compatible kernel collection/cache and platform driver set.
- Provide a root filesystem containing a Darwin-compatible userspace.
- Add serial logging, panic capture, recovery boot entry, and verified rollback.
- Validate first in an emulator; only then use a spare physical disk.

GRUB is not assumed to be a compatible XNU loader. Do not add a GRUB `multiboot`
entry for XNU: XNU is not a generic Multiboot kernel.
