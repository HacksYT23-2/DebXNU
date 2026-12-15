# Pinned XNU x86_64 boot-argument contract

## Source pin and scope

These notes are tied to the XNU revision pinned by Debxnu:

- XNU commit: `a1e26a70f38d1d7daa7b49b258e2f8538ad81650`
- Version: `xnu-11417.121.6`
- ABI header: [`pexpert/pexpert/i386/boot.h`](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/pexpert/pexpert/i386/boot.h)
- BSP entry: [`osfmk/x86_64/start.s`](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/x86_64/start.s)
- BSP initialization: [`osfmk/i386/i386_init.c`](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/i386/i386_init.c)
- VM/memory-map initialization: [`osfmk/i386/i386_vm_init.c`](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/osfmk/i386/i386_vm_init.c)
- Startup-extension loading: [`libsa/bootstrap.cpp`](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/libsa/bootstrap.cpp)
- Upstream build and kernelcache notes: [`README.md`](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/README.md)

This is a source-derived checklist, not a complete Apple boot protocol specification.
It does not authorize passing guessed or zero-filled values to XNU.

## BSP entry-state requirements

At `pstart`, the pinned `start.s` documents:

- 32-bit protected mode.
- Paging disabled.
- Flat 32-bit code, data, and stack segments with base zero and 4-GiB limit.
- `EAX` points to the kernel boot structure (`boot_args`).

The assembly preserves the incoming pointer in `EDI`, switches to the
kernel's low interrupt stack, loads its protected-mode GDT, and rebases the
built-in `BootPML4` and `BootPDPT` structures. It then enables PAE, sets
EFER.LME and EFER.NXE, loads the kernel page-table root into CR3, enables
paging/write-protect in CR0, and far-jumps into the kernel's 64-bit startup
path.

This means the handoff is not simply “jump to the Mach-O RIP.” The loaded
image must preserve the layout and low-address assumptions used by the
pinned startup assembly. The successful standalone transition probe checks
only CPU mode state and a sentinel; it does not prove this kernel-specific
startup sequence will work.

## boot_args ABI

The pinned header defines:

- `sizeof(boot_args) == 4096`
- `Revision == 0` and `Version == 2` for the currently checked ABI constants
- `EfiMemoryRange` as a 40-byte record: 32-bit type and pad followed by
  64-bit physical start, virtual start, page count, and attributes.

Important field offsets in the pinned x86 header are:

| Field | Offset | Width | Meaning / caution |
|---|---:|---:|---|
| `CommandLine` | 8 | 1024 | Kernel command line buffer |
| `MemoryMap` | 1032 | 32-bit | Physical pointer to XNU memory-map records |
| `MemoryMapSize` | 1036 | 32-bit | Total map byte size |
| `MemoryMapDescriptorSize` | 1040 | 32-bit | Stride for each `EfiMemoryRange` record |
| `MemoryMapDescriptorVersion` | 1044 | 32-bit | Descriptor version |
| `VideoV1` | 1048 | 24 | Legacy video information |
| `deviceTreeP` | 1072 | 32-bit | Physical pointer to flattened device tree |
| `deviceTreeLength` | 1076 | 32-bit | Device-tree byte length |
| `kaddr` | 1080 | 32-bit | Physical kernel start address |
| `ksize` | 1084 | 32-bit | Combined kernel text/data/EFI image size |
| `efiRuntimeServicesPageStart` | 1088 | 32-bit | Physical start of runtime-service pages |
| `efiRuntimeServicesPageCount` | 1092 | 32-bit | Runtime-service page count |
| `efiRuntimeServicesVirtualPageStart` | 1096 | 64-bit | Runtime-services virtual base |
| `efiSystemTable` | 1104 | 32-bit | Physical system-table pointer |
| `kslide` | 1108 | 32-bit | Kernel slide |
| `PhysicalMemorySize` | 1144 | 64-bit | Installed physical memory size |
| `Video` | 1192 | 56 | Current video-information structure |
| `KC_hdrs_vaddr` | 1256 | 64-bit | Kernel-collection header address (revision-gated) |

The UEFI diagnostic now has compile-time `sizeof` and `offsetof` assertions
for these structures and critical fields. They check that the fetched XNU
header still matches the assumptions compiled into Debxnu; they do not fill
in or validate a real boot-argument instance.

### Memory map is an XNU structure

The x86 VM initializer casts `boot_args->MemoryMap` to an array of
`EfiMemoryRange`, rejects a zero descriptor size, derives the record count
from `MemoryMapSize / MemoryMapDescriptorSize`, and advances by that
descriptor stride. It reads each range's `PhysicalStart`,
`NumberOfPages`, and `Type`.

The XNU record has the same leading field layout as the standard
UEFI `EFI_MEMORY_DESCRIPTOR`: 32-bit type, 32-bit pad, then the four
64-bit values above. A firmware memory-map buffer may therefore be directly
usable, but only after checking the firmware's returned descriptor size and
version and confirming that the first 40 bytes match the pinned XNU layout.
Do not assume the firmware descriptor stride is exactly 40 bytes: XNU uses
`MemoryMapDescriptorSize` as the per-record stride when walking the array.
Preserve the actual stride if the records are passed through unchanged, or
create a converted `EfiMemoryRange` array with a matching stride. Validate
all multiplications/additions, pointer bounds, and the low-address
representability required by the 32-bit boot_args pointer. Include accurate
reserved, loader, runtime, ACPI, and conventional-memory ranges. The kernel
also uses `PhysicalMemorySize` when establishing its physical map; this is
not a cosmetic field.

### Kernel address and size

The pinned `i386_init.c` computes the initial free physical address from
`kaddr + ksize`, then page-aligns it. The VM initializer derives the kernel
base and slide from `kaddr` and checks consistency with `kslide` when a
dynamic slide is supplied.

The loader must define exactly what contiguous kernel span `kaddr` and
`ksize` describe for the selected image/collection, ensure the end does not
overflow the 32-bit field, and ensure that the memory immediately following
the described span is not accidentally handed to the allocator while it still
contains loader-owned data, a device tree, page tables, or other reserved
objects.

### Kernel collection headers

In the pinned `i386_init.c`, XNU checks
`Version >= 2 && Revision >= 1 && KC_hdrs_vaddr != 0`. When that condition
holds, it runs image sliding/rebasing for Mach-O headers and chained fixups.
The accompanying source comment says the EFI booter has already loaded the
kernel and all `LC_SEGMENT_64` segments for kexts in the primary kernel
collection into their slid addresses.

This is a major loader requirement for a kernel-collection boot. The current
diagnostic uses `Revision == 0`, `Version == 2` only as a compile-time ABI
check and its transition sentinel; that sentinel is not a valid collection
boot configuration. Do not set `Revision = 1` or populate
`KC_hdrs_vaddr` until Debxnu has implemented the corresponding collection
loader and verified the exact format and address semantics.

## Kernel image and startup-extension delivery

The pinned upstream XNU README describes building a kernelcache that
links the kernel and kexts into a single bootable image; its examples use
macOS `kextcache` / `kextd` tooling. Debxnu currently has a validated
`kernel.development` Mach-O artifact, not a constructed, verified boot
image or a target-PC driver set.

The pinned XNU `libsa/bootstrap.cpp` shows two startup-extension paths.
It inspects the primary Mach-O header's `__PRELINK_INFO,__info` section.
When that section contains prelinked metadata, XNU reads extensions from the
primary kernel collection. Otherwise it calls `readBooterExtensions()`, which
looks under the device-tree path `/chosen/memory-map` for properties whose
names begin with `Driver-`. Each property contains a pair of 32-bit values:
the physical address and byte length of a booter-provided kext image. XNU then
maps and wraps those images as startup extensions.

This means a primary kernel collection is the documented upstream route, but
the pinned source also defines a booter-supplied extension route. Debxnu must
choose and implement one complete path: either construct/consume the primary
kernel collection with its prelinked metadata and segment layout, or place
compatible kext images in reserved memory and describe them correctly in the
device tree. Simply jumping to `kernel.development` with no corresponding
extension metadata or booter-provided drivers is not a complete system boot.
For a generic PC, the kext set must also actually support the target chipset,
storage controller, graphics, USB, and networking hardware.

## Required implementation gates

1. Identify the exact bootable kernel or primary kernel-collection artifact
   for the pinned XNU revision, including its kext segment and header format.
2. Specify segment alignment, copy/zero-fill behavior, slide and relocation
   handling, and the complete contiguous span reported by `kaddr`/`ksize`.
3. Build and validate the XNU `EfiMemoryRange` map, final firmware map,
   device tree, command line, framebuffer data, runtime-service regions, and
   all reserved allocations.
4. Construct complete `boot_args` with verified physical pointers and lengths;
   test every field XNU consumes before the first memory-management handoff.
5. Implement the 32-bit protected-mode handoff and kernel's own bootstrap
   page-table transition in QEMU with serial/panic diagnostics.
6. Only after repeatable virtual-machine boots, assess a disposable spare disk.

No physical-disk installer or write path belongs in the project until these
gates are satisfied.
