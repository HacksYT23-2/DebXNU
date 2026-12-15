# Debxnu

**Debxnu** is an x86_64 operating-system research project aiming to combine the
XNU (Mach + BSD) kernel with a Debian-derived userland and package ecosystem.

> **Status: early bring-up scaffold — not a bootable operating system yet.**
>
> This repository does not contain Apple's XNU source, a working XNU bootloader,
> a Darwin userspace, or a bootable installer. It contains a UEFI diagnostic,
> isolated entry/transition probes, a data-only root filesystem skeleton, and
> scripts to fetch and build upstream XNU on a supported macOS build host.
> Do not install anything to a physical disk with this scaffold.

## Architecture target

- CPU: x86_64 / Intel 64
- Firmware target: UEFI
- Kernel: Apple's open-source XNU, X86_64 architecture
- Intended userland: Debian-derived, but **not Linux binaries unchanged**
- Package format goal: .deb metadata and dpkg-compatible package workflows,
  after a Darwin-compatible ABI/runtime exists
- Initial hardware target: physical x86_64 PCs; development should begin
  with a spare disk and recovery media, never the host's primary disk.

## Reality check: XNU is not a drop-in Linux kernel

XNU is a hybrid Mach/BSD kernel with IOKit. Debian packages often contain
Linux-specific binaries and depend on Linux system calls, glibc, systemd, or
Linux kernel interfaces. They will not automatically run on XNU. Debxnu needs
a Darwin-compatible userspace (launchd-style service model or a deliberate
alternative, libc/system libraries, device management, init, and drivers)
before a meaningful Debian package ecosystem can work.

The public XNU source README documents x86_64 builds using the XNU make system
and a macOS SDK. The upstream source is fetched separately by
`scripts/fetch-xnu.sh`. The build script intentionally refuses to pretend
that a generic Debian host can build XNU with a random Linux SDK.

## Repository layout

~~~text
debxnu/
├── README.md
├── Makefile
├── .gitignore
├── .github/
│   └── workflows/
│       ├── uefi-build.yml
│       └── xnu-build.yml
├── config/
│   ├── build.env.example
│   └── target.toml
├── docs/
│   ├── ARCHITECTURE.md
│   ├── BOOT_CHAIN.md
│   ├── XNU_ARTIFACT_ANALYSIS.md
│   ├── ROADMAP.md
│   ├── SAFETY.md
│   ├── ROOTFS.md
│   └── XNU_SOURCE.md
├── scripts/
│   ├── host-check.sh
│   ├── install-debian-tools.sh
│   ├── fetch-xnu.sh
│   ├── fetch-availabilityversions.sh
│   ├── fetch-libdispatch.sh
│   ├── prepare-xnu-build-deps.sh
│   ├── prepare-xnu-trustcache-headers.sh
│   ├── prepare-xnu-availability.sh
│   ├── build-xnu-macos.sh
│   ├── build-uefi.sh
│   ├── build-uefi-transition-probe.sh
│   ├── build-rootfs.sh
│   ├── test-macho-inspector.sh
│   ├── test-xnu-entry-contract.sh
│   ├── test-uefi-transition-probe.sh
│   ├── test-uefi-qemu.sh
│   └── inspect-hardware.sh
├── boot/
│   ├── README.md
│   ├── probes/
│   │   ├── xnu-entry-contract.S
│   │   └── xnu-entry-contract.ld
│   └── uefi/
│       ├── main.c
│       ├── transition-probe.c
│       └── xnu-transition-probe.S
├── kernel/
│   └── README.md
├── userspace/
│   ├── README.md
│   ├── base-files.dirs
│   ├── base-files/
│   └── packages/
│       ├── README.md
│       └── debxnu-base-files.control
└── tools/
    ├── README.md
    ├── inspect-macho.py
    └── make-test-macho.py
~~~

## Quick start on Debian

~~~
cd debxnu
./scripts/host-check.sh
sudo ./scripts/install-debian-tools.sh
make fetch-xnu fetch-availabilityversions
make fetch-libdispatch
~~~

After pushing to GitHub, separate workflows build and test the UEFI
application on Ubuntu and build XNU on an Intel macOS runner. They upload
outputs as temporary Actions artifacts. You can also start either workflow
manually from the repository's Actions page.

This installs common project tools and downloads the pinned upstream XNU,
availability helper, and libdispatch sources into `third_party/`. It does
not build or boot XNU.

## Building XNU (supported macOS build host)

Use an Intel Mac or a macOS build host with Xcode Command Line Tools, a matching
macOS SDK, and the upstream XNU dependencies/headers. Then:

~~~
cd debxnu
./scripts/fetch-xnu.sh
./scripts/fetch-availabilityversions.sh
./scripts/fetch-libdispatch.sh
SDKROOT="$(xcrun --sdk macosx --show-sdk-path)" ./scripts/build-xnu-macos.sh
~~~

The build script prepares the matching XNU headers and `libfirehose_kernel`
dependency in the selected SDK and restores the missing public TrustCache
headers, then invokes the upstream build for
`ARCH_CONFIGS=X86_64` and `KERNEL_CONFIGS=DEVELOPMENT`. Staging into a
system-owned Xcode SDK may prompt for your macOS password. Upstream dependencies
can vary by XNU revision; consult the exact upstream README and release-specific
dependency guidance. It disables warning-as-error by default for this older XNU
revision with Xcode 16.4; set `BUILD_WERROR=1` to restore strict handling.
A successful kernel compile is **not** equivalent to a bootable standalone OS.

## Make targets

~~~
make help
make check-host
make tools-debian       # requires sudo
make fetch-xnu
make build-xnu          # macOS + SDK only
make build-uefi         # Ubuntu/Debian + GNU-EFI
make build-uefi-transition-probe
make test-macho         # host-side Mach-O validation tests
make test-xnu-entry     # QEMU: XNU 32-bit entry-contract probe
make test-uefi-transition # UEFI -> 32-bit test transition in QEMU/OVMF
make test-uefi          # QEMU/OVMF, temporary FAT image; logs retained
make inspect-kernel XNU_KERNEL=/path/to/kernel.development
make test-xnu-layout-audit # read-only segment-alias audit unit tests
make build-rootfs       # Debian-format filesystem skeleton
make inspect-hardware
~~~

`make test-xnu-entry` boots a small 32-bit Multiboot test image in QEMU and
checks the XNU `pstart` entry preconditions: protected mode on, paging and
long mode inactive, interrupts disabled, flat 32-bit ring-0 segments, and
`EAX` pointing to a low-memory revision-0/version-2 `boot_args` sentinel.
It tests the CPU/ABI contract in isolation. It is not an EFI transition
trampoline, does not build complete XNU boot arguments, and does not enter the
XNU kernel. QEMU logs are retained under
`build/logs/xnu-entry-contract/`.

`make test-uefi-transition` builds a separate EFI application and runs it
under QEMU/OVMF. It creates a low 4-level identity map for the first 4 GiB,
checks that its in-image transition code and GDT are below 4 GiB, allocates a
low stack and ABI sentinel, gets the final UEFI memory map, calls
`ExitBootServices`, and transitions from long mode through a 32-bit
compatibility segment into legacy protected mode with paging off. The dummy
entry checks `CR0.PE`, `CR0.PG`, `EFER.LMA`, `EFER.LME`, interrupt state,
flat selectors and the `EAX` sentinel pointer. The QEMU debugcon log is
retained under `build/logs/uefi-transition-probe/`. CI run
[49104953631](https://github.com/HacksYT23-2/DebXNU/actions/runs/49104953631)
passed and recorded the expected `DEBXNU_UEFI_LONGMODE_EXIT_PASS` marker.
This validates the mode transition under that OVMF/QEMU configuration; it is
**not** an XNU loader, does not construct complete XNU `boot_args` or a device
tree, and does not execute XNU. The transition probe has no return to firmware
after `ExitBootServices` and must only be run in the emulator.

`make build-rootfs` creates a data-only Debian package and an unpacked root
filesystem skeleton under `build/`. It establishes the target layout but is
not a bootable Debian installation or a complete Debxnu userspace. When
rebuilding, the previous `build/rootfs` tree is preserved under
`build/.rootfs-backup.*/rootfs` instead of being silently deleted; inspect and
remove backups manually after confirming they are no longer needed. See
[`docs/ROOTFS.md`](docs/ROOTFS.md).

The ordinary UEFI target builds a diagnostic and image-validation prototype,
not an XNU loader. It checks firmware graphics and memory-map services,
verifies the pinned `boot_args` ABI, and validates x86_64 Mach-O load-command,
segment/section table, and `LC_UNIXTHREAD` entry-point bounds before exiting
without handoff. `make test-macho` exercises the host-side validator against
valid and malformed fixtures. `make inspect-kernel
XNU_KERNEL=/path/to/kernel.development` inspects a real XNU artifact and
verifies its entry point is located in file-backed segment data without
executing it. `make test-xnu-layout-audit` checks candidate low-32-bit segment aliases for address-space wrap and overlap and verifies that the entry point is file-backed. The report is an arithmetic audit only; it does not establish physical loading rules or a bootable image. See [`docs/XNU_LAYOUT_AUDIT.md`](docs/XNU_LAYOUT_AUDIT.md).
To have the QEMU diagnostic inspect a real artifact, run
`XNU_KERNEL=/path/to/kernel.development QEMU_MEMORY=8G make test-uefi`; the
QEMU test logs (serial output and QEMU CPU/guest-error diagnostics) are retained
in `build/logs/uefi-test/`. The local QEMU test defaults to 8 GiB RAM; set
`QEMU_MEMORY=512M` to use less. These tests do not execute XNU. The loader build
can be developed on Ubuntu, but an upstream XNU kernel build still requires
the macOS SDK/toolchain described above. The GitHub Actions workflow can run
the XNU build on an Intel macOS runner and publish its kernel output as a
downloadable Actions artifact; it does not make the kernel bootable.

See [`docs/XNU_ARTIFACT_ANALYSIS.md`](docs/XNU_ARTIFACT_ANALYSIS.md) for the
fresh kernel artifact's entry bytes, symbols and candidate low-memory segment
layout. Treat those addresses as a loader hypothesis, not a proven
physical-load contract.

See [`docs/XNU_BOOT_ARGS.md`](docs/XNU_BOOT_ARGS.md) for the pinned XNU `boot_args` field requirements, exact entry-state contract, memory-map format, and kernel-collection prerequisite. The UEFI build now checks key ABI sizes and offsets at compile time.

## Upstream

- XNU: https://github.com/apple-oss-distributions/xnu
- XNU build instructions: https://github.com/apple-oss-distributions/xnu/blob/main/README.md

See `docs/BOOT_CHAIN.md` before attempting any physical boot work.
