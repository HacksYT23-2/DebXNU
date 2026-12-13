# Pinned XNU DEVELOPMENT artifact analysis

## Artifact identity

- Repository revision: `a1e26a70f38d1d7daa7b49b258e2f8538ad81650` (`xnu-11417.121.6`)
- CI workflow run: [49101725405](https://github.com/HacksYT23-2/DebXNU/actions/runs/49101725405)
- Artifact name: `xnu-x86_64-development`
- File: `kernel.development`
- Size: 23,621,584 bytes
- SHA-256: `5803cfd500574a6cf52d7c93d4aba2aef49ae66acea6b1abc20aa1c60f912680`
- Mach-O: 64-bit, x86_64, `MH_EXECUTE`
- `LC_UNIXTHREAD` RIP: `0xffffff8000100000`

The host-side Mach-O inspector and the UEFI diagnostic both validated the
fresh artifact's load commands, segment/section bounds, and that the recorded
RIP lies within file-backed `__HIB` bytes. This is image-structure validation,
not evidence that the kernel has been loaded correctly or can boot.

## Entry bytes and required low addresses

The Mach-O symbol table places `__start` and `pstart` at
`0xffffff8000100000`, in `__HIB,__text`. The entry instruction bytes are at file
offset `0x1069000`. Disassembling those bytes as 32-bit x86 shows:

- `0x00100000`: `mov %eax,%edi` — preserve the boot-structure pointer.
- `0x00100002`: `mov $0x1ac000,%esp` — install the early low interrupt stack.
- `0x00100007`: `mov $0x101040,%eax`; `lgdtl (%eax)` — load the early GDT.
- `0x0010000f`: `mov $0x105000,%eax` — address the `BootPML4` structure.
- `0x0010001c`: `mov $0x106000,%edx` — address the `BootPDPT` structure.
- The subsequent startup sequence sets PAE, enables long mode/NX, loads CR3,
  enables paging, and far-jumps to the 64-bit startup path.

The symbol table independently identifies:

| Symbol | Linked virtual address | Low 32-bit alias used by early code |
| --- | ---: | ---: |
| `__start` / `pstart` | `0xffffff8000100000` | `0x00100000` |
| `_protected_mode_gdtr` | `0xffffff8000101040` | `0x00101040` |
| `_BootPML4` | `0xffffff8000105000` | `0x00105000` |
| `_BootPDPT` | `0xffffff8000106000` | `0x00106000` |
| `_low_eintstack` | `0xffffff80001ac000` | `0x001ac000` |

These addresses come from the actual pinned build, not an assumed generic
XNU layout.

## Candidate low-memory segment placement

Taking each non-empty segment's low 32 bits of `vmaddr` produces this
non-overlapping candidate layout. The early 32-bit entry code and bootstrap
objects reference addresses in the low alias range.

| Segment | Candidate base | `vmsize` | Candidate end |
| --- | ---: | ---: | ---: |
| `__HIB` | `0x00100000` | `0x000b1000` | `0x001b1000` |
| `__TEXT` | `0x00200000` | `0x00c00000` | `0x00e00000` |
| `__DATA` | `0x00e00000` | `0x002b6000` | `0x010b6000` |
| `__DATA_CONST` | `0x010b6000` | `0x00110000` | `0x011c6000` |
| `__KLDDATA` | `0x011c6000` | `0x000a3000` | `0x01269000` |
| `__VECTORS` | `0x01269000` | `0x00001000` | `0x0126a000` |
| `__KLD` | `0x0126a000` | `0x00002000` | `0x0126c000` |
| `__LASTDATA_CONST` | `0x0126c000` | `0x00001000` | `0x0126d000` |
| `__LINKINFO` | `0x0126d000` | `0x0004b000` | `0x012b8000` |
| `__LINKEDIT` | `0x012b8000` | `0x00520000` | `0x017d8000` |

All non-empty candidate segment ranges are non-overlapping and end below
`0x01800000` (24 MiB). This is a useful loader-layout hypothesis for the
specific artifact. It is **not yet a verified XNU physical-load contract**.
Before using it, the loader must confirm all segment alignment and copy rules,
zero-fill behavior, slide/relocation requirements, kernel image/collection
format, and the precise relationship between Mach-O virtual addresses and
physical destinations. It must also ensure no segment overlaps the boot
arguments, final memory map, device tree, page tables, stack, runtime regions,
or firmware-reserved ranges.

## Boot handoff requirements that remain open

The pinned `osfmk/x86_64/start.s` requires the BSP to enter at `pstart` in
32-bit protected mode with paging disabled and flat 32-bit code/data/stack
segments; `EAX` must point at the kernel boot structure. The pinned
`pexpert/pexpert/i386/boot.h` defines a 4096-byte `boot_args`, revision 0,
version 2. Several important physical-address fields are only 32 bits wide.

The separate UEFI transition probe exercises the CPU mode change and a small
ABI sentinel only. It does not create real XNU `boot_args`, produce a device
tree, load these Mach-O segments, or call XNU. A valid `kernel.development`
artifact is not by itself proof of a complete bootable kernel collection or
platform driver set.

Do not point the current loader at this artifact or attempt a physical-disk
boot. The next kernel-loader work must implement and test the exact segment
loading and full handoff in a disposable QEMU VM first.
