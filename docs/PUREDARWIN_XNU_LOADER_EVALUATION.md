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

The current Debxnu build uses static XNU `SLIDE=4`. The pinned XNU build
rules shift linked kernel addresses by `SLIDE << 21`, so this is an 8 MiB
link-time shift from the default `SLIDE=0` layout. The low 32-bit alias of
the first kernel segment is therefore expected to begin at `0x00900000`.
The XNU loader keeps runtime `boot_args.kslide = 0`: XNU uses the statically
shifted symbols as-is, rather than applying an additional runtime slide.

This is deliberately different from the earlier 8 MiB runtime-slide attempt.
The kernel collection path is handled by XNU's own fileset rebase logic, so
the loader must not apply a second manual runtime slide to the kernel. The
loader patch uses the low 32-bit alias of the built image's lowest segment as
the physical destination and sets `boot_args.kaddr` to that same base.

Before the loader continues, it reads the live UEFI memory map and accepts the
whole kernel destination only when every byte is covered by
`EfiConventionalMemory`, `EfiBootServicesCode`, or
`EfiBootServicesData`. It rejects a destination that overlaps the fixed
boot-info block at 40 MiB and fails closed if the map has a gap or a reserved
descriptor. The expected CI interval is from `0x00900000` to below
`0x02800000` (40 MiB).

This is a preflight check, not a complete reservation protocol. UEFI's memory
map can change before `ExitBootServices`, so the final map and all loader
reservations still require validation. Passing this check alone does not
prove a successful XNU boot.

## Kernel-only collection versus a complete boot collection

Debxnu now builds a **kernel-only `MH_FILESET`** from the pinned
`kernel.development` artifact using PureDarwin `kc-tools`, pinned to
`05e5ed6a42533cfc4330559484e74b6dedeae51e` (BSD-3-Clause). The
`kc-builder` command permits a kernel-only collection for bring-up
validation when no `-kext` inputs are given. The output is checked by
`tools/inspect-kernel-collection.py` for its x86_64 `MH_FILESET` header,
`MH_DYLIB_IN_CACHE` flag, `com.apple.kernel` entry, chained-fixups command,
entry point, segment bounds, and expected low physical alias.

This is a meaningful step beyond booting the raw `kernel.development`
Mach-O: it exercises XNU's kernel-collection entry path and the
`KC_hdrs_vaddr` boot argument. It is **not** a complete general-purpose
kernel collection because it contains no boot-time kexts. Storage, ACPI,
interrupt-controller, platform, console, and filesystem drivers remain
unprovided by this kernel-only collection.

A successful loader jump or an early XNU banner/panic is bring-up evidence,
not a usable operating system. Debxnu still needs a compatible boot-time
kext set, correct device tree and memory map, root filesystem, init, libc,
shell, native package integration, hardware support, installer, and recovery
path. A kernel-only collection build matching XNU 11417 is the first
collection-format milestone, not the final OS image.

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
- [x] Add a fail-closed UEFI memory-map preflight for the full physical
      kernel destination and require its serial marker in the QEMU test.
- [x] Add a configurable, validated `XNU_SLIDE` setting to the macOS build script.
- [x] Pin PureDarwin `kc-tools` and add a kernel-only `MH_FILESET` build path.
- [x] Add a structural inspector for the kernel-only collection.
- [ ] Build XNU with static `SLIDE=4` in CI and validate the low alias.
- [ ] Build the patched loader and `kc-builder` in CI.
- [ ] Generate and inspect the kernel-only collection in CI.
- [ ] Run the candidate with the kernel-only collection in QEMU.
- [ ] Record whether the loader reaches its kernel-jump marker.
- [ ] Record whether real XNU startup output (banner or panic) is observed.
- [ ] Build and validate a matching XNU 11417 kernel collection.
- [ ] Reach a repeatable XNU boot in QEMU.
- [ ] Develop a Darwin-compatible minimum userspace.
