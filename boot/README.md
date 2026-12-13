# Boot subsystem

`uefi/main.c` is a UEFI diagnostic application, not yet an XNU loader. It
reports GOP and memory-map availability, compile-time checks the pinned XNU
x86 `boot_args` ABI, and validates an optional
`EFI/DEBXNU/kernel.development` Mach-O file. Validation includes load-command
bounds, segment file/virtual ranges, section-table sizing, and the x86_64
`LC_UNIXTHREAD` entry point (including verifying that RIP is in a file-backed
segment). The app then returns to firmware without transferring control to
XNU.

## XNU entry-contract probe

Run `make test-xnu-entry` to build and run the standalone assembly probe in
QEMU. QEMU's Multiboot v1 test loader supplies a 32-bit protected-mode
environment; the probe checks `CR0.PE=1`, `CR0.PG=0`, `EFER.LMA=0`,
`EFLAGS.IF=0`, flat 32-bit ring-0 code/data descriptors, and a low-memory
`EAX` pointer to a revision-0/version-2 `boot_args` sentinel.

This is an isolated CPU/ABI contract test. It does not model the actual
64-bit UEFI-to-32-bit transition, construct a complete XNU boot structure,
load XNU segments, or execute the XNU kernel. It is not a GRUB configuration
for XNU and must not be used as an XNU boot path.

## UEFI long-mode exit probe

Run `make test-uefi-transition` to build a separate EFI application and boot it
under QEMU/OVMF. The app allocates a low-memory 4-level identity map for the
first 4 GiB, verifies its in-image position-independent transition blob
and GDT are below 4 GiB, creates a 4096-byte ABI sentinel and a low stack,
obtains the final UEFI memory map, and calls `ExitBootServices`. The in-image
transition blob switches to its low page tables, enters a 32-bit compatibility
code segment, disables paging (which clears `EFER.LMA`), clears `EFER.LME`
with paging off, reloads flat 32-bit data selectors, and jumps to a dummy
entry. That entry verifies protected mode, paging/long mode off, interrupts
disabled, the expected selectors, and the `EAX` boot-structure pointer. It
reports via QEMU debugcon and exits through the test-only
`isa-debug-exit` device.

This probe passed in GitHub Actions run
[49104953631](https://github.com/HacksYT23-2/DebXNU/actions/runs/49104953631).
Its captured debugcon output included the expected
`DEBXNU_UEFI_LONGMODE_EXIT_PASS` marker with paging, long mode, and interrupts
disabled and the test `boot_args` pointer in `EAX`. This verifies the
transition under that QEMU/OVMF configuration only. It still does **not** load
XNU, build real XNU `boot_args`, create an Apple device tree, load Mach-O
segments, or perform an XNU handoff. The test has no return path after
`ExitBootServices` and is deliberately separate from the normal UEFI
diagnostic. The low-memory identity map is test scaffolding, not a production
loader memory map.

## Other tests

Build the EFI diagnostic with `make build-uefi` on Ubuntu/Debian after
installing GNU-EFI and a C toolchain. Fetch the pinned XNU source first because
the build checks its `boot_args` definition. Output is written to
`build/uefi/BOOTX64.EFI`.

Run `make test-macho` for host-side valid/malformed parser fixtures. Run
`make test-uefi` for the UEFI diagnostic under QEMU/OVMF. The QEMU test creates
a temporary FAT-backed disk and removes it afterward. Serial output and QEMU
CPU/guest-error diagnostics are retained under `build/logs/uefi-test/`.
By default the VM is assigned 8 GiB; set `QEMU_MEMORY=512M` to use less.
To inspect a real XNU artifact during the diagnostic test, set
`XNU_KERNEL=/path/to/kernel.development`.

See [`../docs/XNU_ARTIFACT_ANALYSIS.md`](../docs/XNU_ARTIFACT_ANALYSIS.md) for
the observed layout of the fresh pinned XNU build. Do not treat its candidate
segment addresses as a finalized load contract.

Do not try to boot the XNU kernel directly with GRUB. Kernel
image/collection handling, the supported x86 XNU boot protocol, complete boot
arguments, device tree/platform data, required extensions, and a compatible
root filesystem still need implementation and testing. The normal UEFI
diagnostic never writes to storage.
