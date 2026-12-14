# XNU kernel image and UEFI handoff requirements

This document is the implementation gate for moving Debxnu from its current
UEFI diagnostic to a real XNU boot attempt. It records the requirements
supported by the pinned source and separates verified facts from assumptions.
It is deliberately conservative: no physical-disk boot or final segment loader
should be attempted until the checks in this document have passed in QEMU.

## Pinned target

- XNU source: `a1e26a70f38d1d7daa7b49b258e2f8538ad81650`
- Upstream release: `xnu-11417.121.6` / Darwin 24.5.0
- Architecture/configuration: `X86_64` / `DEVELOPMENT`
- Firmware: x86_64 UEFI
- Initial validation target: QEMU + OVMF; physical hardware only after QEMU

The build artifact currently recorded in
[`XNU_ARTIFACT_ANALYSIS.md`](XNU_ARTIFACT_ANALYSIS.md) is a 23,621,584-byte
Mach-O `kernel.development`. Its SHA-256 is
`5803cfd500574a6cf52d7c93d4aba2aef49ae66acea6b1abc20aa1c60f912680`.
A different local artifact must be identified by its own hash and inspected
again; do not assume that two files with the same name are interchangeable.

## Important distinction: kernel binary versus bootable kernel image

A successful XNU DEVELOPMENT compile produces a kernel Mach-O. It does not,
by itself, provide the complete set of kernel extensions and boot metadata
needed for a normal macOS boot. Apple's XNU build README has a separate
"Building KernelCaches" section and documents generating a kernelcache that
links the kernel and kexts into a bootable image. The exact cache format and
extension set must be selected for the XNU revision and target platform.

Debxnu must therefore identify and validate the complete boot payload before
implementing a final loader. The current repository does not yet produce a
kernel collection/kernelcache for the Debxnu target. A kernel file passing
the Mach-O inspector is only a structural-validation result.

References:
- [Pinned XNU source revision](https://github.com/apple-oss-distributions/xnu/tree/a1e26a70f38d1d7daa7b49b258e2f8538ad81650)
- [XNU build README](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/README.md)
- [XNU x86 boot arguments](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/pexpert/pexpert/i386/boot.h)
- [XNU x86_64 entry assembly](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/x86_64/start.s)
- [XNU early VM initialization](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/i386/i386_vm_init.c)

## Entry-state contract verified from the pinned source

The XNU `pstart` entry is not a normal 64-bit UEFI application entry point.
The pinned `start.s` is assembled in 32-bit mode. Before entering it, a loader
must establish the source-expected CPU state:

- CPL0, 32-bit protected mode active.
- Paging disabled; long mode inactive.
- Flat 32-bit code, data, and stack segments installed.
- Interrupts disabled.
- `EAX` contains the physical pointer to the XNU boot structure.
- The entry point, early stack, GDT, and bootstrap page-table data referenced
  by the first instructions are reachable at the expected low addresses.

The early startup code sets its own low stack and uses low-address aliases for
its GDT and bootstrap page tables before enabling PAE, long mode, and paging.
The isolated QEMU transition test proves only that Debxnu can reach a dummy
entry with the required CPU state. It does not prove that the real XNU boot
structure or kernel image is correct.

## Boot-argument and low-memory constraints

The pinned x86 `boot_args` ABI is 4096 bytes and version 2. Revision 0 is the
baseline; revision 1 is also supported and adds `KC_hdrs_vaddr`. The pinned
`osfmk/i386/i386_init.c` reads that field when `Version >= 2` and `Revision >= 1`
to identify the kernel-collection headers for slide/rebase handling. The
candidate PureDarwin loader's x86 structure was compared field-by-field with
the pinned `pexpert/pexpert/i386/boot.h` and matches its field order and types.
This source-level comparison does not yet prove all populated values or device
tree properties are correct at runtime.

The structure contains 32-bit physical-address fields, including the kernel
address/size, memory-map information, device-tree pointer/length, and EFI
system-table address. Before handoff, the loader must verify every referenced
physical range is below 4 GiB, correctly aligned, reserved, and represented
consistently in the final map.

Requirements:

1. Place `boot_args` and every object referenced by its 32-bit physical
   pointer fields below 4 GiB, with the alignment required by the pinned
   headers.
2. Ensure the selected kernel load addresses and all early XNU bootstrap
   structures agree with the low-address aliases used by `pstart`.
3. Build the device tree using the exact XNU revision's expected format and
   properties. A placeholder pointer is not sufficient.
4. Describe the final usable and reserved memory regions correctly; do not
   advertise firmware-reserved memory as available.
5. Set `kaddr`, `ksize`, `kslide`, EFI fields, and memory-map fields only
   according to the semantics in the pinned source. Do not copy a static
   build-time slide index into a runtime slide field without source proof.

The current candidate low-alias segment map in
[`XNU_ARTIFACT_ANALYSIS.md`](XNU_ARTIFACT_ANALYSIS.md) spans
`0x00100000` through `0x017d8000` for the recorded SLIDE=0 artifact. This is
an observation for that exact binary, not a generic XNU rule and not a
verified physical-placement contract.

## Segment loading and slide policy

Before writing a segment loader, the implementation must establish from the
pinned source and produced artifact:

- which image/container the booter must load (standalone Mach-O, kernelcache,
  or kernel collection);
- exact segment and section alignment, file-backed copy lengths, and zero-fill
  behavior;
- whether and how any relocation/rebase information is applied;
- the intended relationship between Mach-O `vmaddr`, physical destination,
  `boot_args.kaddr`, and the kernel's low 32-bit bootstrap aliases;
- the correct static build slide and runtime `kslide` semantics;
- all memory reservations required for the kernel, boot arguments, device
  tree, page tables, stacks, firmware runtime services, and other payloads.

The current bring-up target uses static XNU `SLIDE=4`, which shifts
the linked kernel addresses by `4 << 21` (8 MiB). The expected low 32-bit
physical alias of the first kernel segment is `0x00900000`. For this
statically shifted image the loader keeps runtime `boot_args.kslide = 0`;
it does not apply another manual slide or local-relocation pass to the
kernel. The loader sets `boot_args.kaddr` to the low 32-bit alias of the
image's lowest segment and uses the same value when calculating the runtime
services VA window.

The loader preflight accepts the complete low physical image span only when
the live UEFI map covers it entirely with Conventional or Boot Services
memory, and rejects any range past the fixed boot-info block at 40 MiB. The
expected test span is `0x00900000` to below `0x02800000`. This preflight
does not reserve the destination through the final map-key transition; the
final map and reservations still require validation at `ExitBootServices`.

Debxnu now uses the pinned PureDarwin `kc-tools` builder to produce a
kernel-only `MH_FILESET` collection. This collection has a
`com.apple.kernel` entry and is intended to exercise XNU's fileset
initialization and `KC_hdrs_vaddr` path. No boot-time kexts are included, so
it is not yet a complete PC boot collection.

## UEFI finalization requirements

The real loader must:

1. Parse and validate the complete kernel payload before making irreversible
   boot changes.
2. Allocate all kernel and boot data at verified addresses and record every
   reservation.
3. Build final page tables and the complete XNU boot structure/device tree.
4. Obtain the final UEFI memory map only after allocations are complete.
5. Call `ExitBootServices` with the matching map key; handle a stale map key
   by reacquiring the map and retrying without making new allocations.
6. Transfer control through the tested long-mode-to-32-bit protected-mode
   trampoline. No UEFI Boot Services calls are permitted after successful
   `ExitBootServices`.
7. Emit serial/debug diagnostics before handoff and preserve a QEMU log that
   distinguishes loader failure, early XNU panic, and successful kernel entry.

The existing transition-probe assembly is test scaffolding. It must not be
reused as a production loader without integrating the actual memory map,
page tables, image layout, boot arguments, and error handling.

## Hardware bring-up scope

The initial hardware target is the documented x86_64 PC, but a public XNU
`X86_64` build does not imply support for arbitrary PC devices. The first
boot milestone should use a controlled QEMU machine and a deliberately minimal
platform/device configuration. GPU acceleration, Wi-Fi, audio, power
management, and broad PCI support are separate driver/platform projects.

Do not promise a usable Debian package ecosystem at kernel-entry milestone.
Debian packages frequently contain Linux-ABI executables. A usable Debxnu
userspace still needs a compatible process ABI, libc/system libraries, init,
device management, filesystem policy, console shell, and native package
integration or ports.

## Required validation gates

A gate is complete only when its evidence is checked into CI or attached to
the corresponding build:

- [ ] Identify the complete boot payload format and produce a matching
      kernelcache/kernel collection for the pinned XNU build.
- [ ] Add a host-side inspector for the exact payload and all referenced
      sub-images/collections; reject unsupported formats explicitly.
- [ ] Establish static-slide and runtime-slide semantics from the pinned
      source and verify the final linked addresses.
- [ ] Add a UEFI memory-map reservation planner with overflow, overlap,
      alignment, and below-4-GiB checks.
- [ ] Construct and validate a complete pinned-revision `boot_args` and
      device tree in host tests before using them in firmware.
- [ ] Add QEMU tests for allocation, final memory-map handling, and
      `ExitBootServices` retry behavior.
- [ ] Integrate the real payload and boot data into the transition trampoline.
- [ ] Reach the real XNU `pstart` entry in QEMU and preserve serial/debug logs.
- [ ] Demonstrate a repeatable QEMU boot before any physical-disk experiment.

Until these gates are met, the UEFI app remains a diagnostic, not an installer
or bootable OS. Never install it to the daily-use disk.
