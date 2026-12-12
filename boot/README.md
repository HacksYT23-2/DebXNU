# Boot subsystem

`uefi/main.c` is the first UEFI application prototype. It reports UEFI GOP and
memory-map availability, checks the pinned XNU `boot_args` ABI at compile time,
and validates the header and segment bounds of an optional
`EFI/DEBXNU/kernel.development` Mach-O file. It then exits without transferring
control to a kernel. This is metadata validation, not a kernel loader.

Build it with `make build-uefi` on Ubuntu/Debian after installing GNU-EFI and a
C toolchain. Fetch the pinned XNU source first because the build checks its
`boot_args` definition. Output is written to `build/uefi/BOOTX64.EFI`.
Run `make test-uefi` to execute it under QEMU/OVMF. That test creates a temporary
FAT-backed virtual disk with a synthetic Mach-O fixture and removes it when QEMU
exits or reaches its timeout.

This is not an XNU loader and is not a bootable Debxnu image. The UEFI app uses
firmware interfaces and reads files from its boot volume; it never writes to
storage.
Do not treat this directory as an EFI System Partition or try to boot the XNU
kernel directly with GRUB. Kernelcache handling, x86 XNU handoff structures,
platform data, and a compatible root filesystem must be implemented and tested
before enabling a kernel transfer.
