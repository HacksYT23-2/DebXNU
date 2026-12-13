# Boot subsystem

`uefi/main.c` is a UEFI diagnostic application, not yet an XNU loader. It
reports GOP and memory-map availability, compile-time checks the pinned XNU
x86 `boot_args` ABI, and validates an optional
`EFI/DEBXNU/kernel.development` Mach-O file. Validation includes load-command
bounds, segment file/virtual ranges, section-table sizing, and the x86_64
`LC_UNIXTHREAD` entry point (including verifying that RIP is in a file-backed
segment). The app then returns to firmware without transferring control to
XNU.

Build it with `make build-uefi` on Ubuntu/Debian after installing GNU-EFI and a
C toolchain. Fetch the pinned XNU source first because the build checks its
`boot_args` definition. Output is written to `build/uefi/BOOTX64.EFI`.

Run `make test-macho` for host-side valid/malformed parser fixtures. Run
`make test-uefi` for the UEFI diagnostic under QEMU/OVMF. The QEMU test creates
a temporary FAT-backed disk and removes it afterward. Serial output and QEMU
CPU/guest-error diagnostics are retained under `build/logs/uefi-test/`.
By default the VM is assigned 8 GiB; set `QEMU_MEMORY=512M` to use less RAM.
To inspect a real XNU artifact during the diagnostic test, set
`XNU_KERNEL=/path/to/kernel.development`.

The test does not execute XNU and does not prove the OS can boot. Do not treat
this directory as a complete EFI System Partition or try to boot the XNU kernel
directly with GRUB. Kernel image/collection handling, the supported x86 XNU
boot protocol, boot arguments, device tree/platform data, required extensions,
and a compatible root filesystem still need implementation and testing.
The current UEFI application never writes to storage.
