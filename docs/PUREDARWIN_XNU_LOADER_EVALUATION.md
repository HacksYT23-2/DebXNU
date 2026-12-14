# External XNU loader evaluation

## Decision

Use PureDarwin's x86_64 GNU-EFI loader as a pinned integration candidate for
the first real XNU handoff experiment. Build it separately from Debxnu's
existing diagnostic loader. Do not replace `boot/uefi/main.c` until the
candidate has passed repeatable QEMU tests against Debxnu's exact XNU artifact.

- Upstream: https://github.com/PureDarwin/xnu-loader
- Pinned commit: `8295cd89c184785896d007d0554b398d22d8e32f`
- License: BSD-3-Clause (retain the upstream LICENSE with any binary or
  redistributed source).
- Intended architecture: x86_64 UEFI, QEMU + OVMF first.
- Debxnu XNU target: `a1e26a70f38d1d7daa7b49b258e2f8538ad81650`
  (`X86_64` / `DEVELOPMENT`, Darwin 24.5.0).

The upstream README describes loading a Mach-O or a `kc-tools` kernel
collection, constructing XNU boot arguments, exiting UEFI Boot Services,
placing image segments, and switching from 64-bit UEFI execution to XNU's
32-bit protected-mode entry. Those are the missing stages in Debxnu's current
diagnostic application. The upstream README's boot claim has **not** yet been
independently reproduced by Debxnu CI.

## ABI comparison

The candidate loader's x86 `include/boot.h` was compared with the pinned
XNU `pexpert/pexpert/i386/boot.h`. The field order and types match for the
boot_args structure, including the 4096-byte size, Version 2, and the
Version 2 / Revision 1 `KC_hdrs_vaddr` field.

The pinned XNU defines:

- `kBootArgsVersion = 2`
- `kBootArgsRevision = 0`
- `kBootArgsRevision1 = 1`, which adds `KC_hdrs_vaddr`

Pinned `osfmk/i386/i386_init.c` examines `KC_hdrs_vaddr` when
`Version >= 2` and `Revision >= 1`, then invokes kernel-collection
slide/rebase handling. Therefore the candidate loader's Revision 1 setting
is supported by this XNU revision. This is a source-level ABI comparison,
not proof that every populated boot argument or device-tree property is
correct at runtime.

Pinned-source references:
- https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/pexpert/pexpert/i386/boot.h
- https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/i386/i386_init.c
- https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/i386/i386_vm_init.c
- https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/x86_64/start.s

## Slide policy

The Debxnu integration patch keeps the XNU binary at static build
`SLIDE=0`, enables the candidate loader's runtime relocation path, and sets
`boot_args.kslide = 4 * 0x200000 = 0x800000` (8 MiB). The loader therefore
plans to place the physical image at `0x00900000`. This follows the pinned
XNU's early VM contract: `vm_kernel_slide` is derived from
`boot_args.kaddr - 0x00100000` and must equal `boot_args.kslide`. The
candidate relocates its segment targets and local relocation entries by the
same runtime slide.

This is intended to avoid the 8–9 MiB ACPI NVS range present in the captured
UEFI Shell map supplied during bring-up. Before staging the rest of the boot
state, the patched loader obtains the live UEFI map and accepts the complete
kernel destination only when every byte is covered by
`EfiConventionalMemory`, `EfiBootServicesCode`, or
`EfiBootServicesData`; it also rejects overlap with the fixed boot-info
block at 40 MiB. The QEMU test requires a serial marker proving this check
passed before it accepts the kernel-jump marker. If the map does not satisfy
the check, the loader fails closed rather than copying over reserved memory.

The map preflight is deliberately conservative but is not yet a complete
reservation protocol: the final map can change before `ExitBootServices`,
and the later XNU memory-map accounting still needs verification. A pass is
evidence that the captured preflight map described a reclaimable destination,
not proof of a usable boot. Do not promote the earlier static `SLIDE=12`
experiment; its range-fit test did not validate linker/bootstrap semantics.

## Raw kernel versus kernel collection

The initial CI experiment may supply the pinned `kernel.development` Mach-O
as a **kernel-entry smoke-test input**. It is not a complete general-purpose
system image. Apple's pinned XNU README has a separate KernelCaches section
and explains that a kernelcache links the kernel and boot-time kexts.

A successful loader transfer or early XNU banner/panic would be useful
bring-up evidence, but would not establish a working device-driver set,
root filesystem, init, libc, shell, Debian package compatibility, installer,
or bootable desktop. A kernel collection build matching XNU 11417 remains a
separate required task.

## Integration boundaries

1. Download the pinned upstream source into a generated build directory; do
   not create a nested Git repository in the Debxnu source tree.
2. Build the candidate EFI application with GNU-EFI/CMake on Ubuntu.
3. Retain the upstream BSD-3-Clause LICENSE with the generated binary and
   record the exact source commit.
4. Stage a temporary FAT ESP for QEMU only. Do not write to the developer's
   physical EFI partition or disk.
5. Keep the existing Debxnu diagnostic application and its tests intact.
6. Store all serial and QEMU debug logs as CI artifacts.
7. Treat a loader jump marker, a real XNU entry/banner, an early XNU panic,
   and a usable userspace as four different results.

## Current status

- [x] Identify and pin a candidate x86_64 UEFI loader.
- [x] Compare its x86 boot_args layout with pinned XNU 11417.
- [x] Verify pinned XNU accepts Version 2 / Revision 1 boot_args and
      `KC_hdrs_vaddr`.
- [x] Add an 8 MiB runtime slide while retaining static XNU `SLIDE=0`.
- [x] Add a fail-closed UEFI memory-map preflight for the full physical
      kernel destination and require its serial marker in the QEMU test.
- [ ] Build the patched candidate loader in Debxnu CI.
- [ ] Run the candidate with the exact pinned `kernel.development` in QEMU.
- [ ] Record whether the loader reaches its kernel-jump marker.
- [ ] Record whether real XNU startup output (banner or panic) is observed.
- [ ] Build and validate a matching XNU 11417 kernel collection.
- [ ] Reach a repeatable XNU boot in QEMU.
- [ ] Develop a Darwin-compatible minimum userspace.
