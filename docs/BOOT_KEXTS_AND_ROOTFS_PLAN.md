# Boot-time drivers and minimum userspace plan

## Purpose and current boundary

The current CI target builds an XNU 11417.121.6 x86_64 DEVELOPMENT kernel,
wraps it in a kernel-only `MH_FILESET`, and enters it through a separately
built UEFI loader. A captured QEMU run reaches the Darwin 24.5.0 banner,
completes early VM/EFI initialization and reaches IOKit, then panics in the
built-in `IOPanicPlatform` fallback because no ACPI `IOPlatformExpert` driver
is present. The kernel-only collection has no boot-time KEXT payload and
cannot provide a normal PC boot or mount a root filesystem.

This plan now starts at the confirmed ACPI/platform-expert blocker. It does
not treat a loader jump marker or kernel banner as a complete boot, and it
does not copy prebuilt KEXT binaries from another XNU build. See
[ACPI platform expert bring-up](ACPI_PLATFORM_EXPERT_BRINGUP.md) for the
source-level panic diagnosis and required next steps.

## Reference system and compatibility warning

PureDarwin's public x86_64 target is a useful reference for the work still
required. Its current main tree is pinned to the XNU 12377 toolchain family,
whereas DebXNU currently builds Apple's XNU 11417.121.6 (Darwin 24.5.0).
Its kext list and its compiled binaries are therefore **not drop-in inputs**
for the DebXNU 11417 kernel.

References inspected for this plan:

- PureDarwin source revision: `37aa1bf7ac26b17fa62f9d4c22433b0975fba8a0`
- PureDarwin XNU input family: `xnu-12377`
- PureDarwin x86_64 kext manifest: `nix/lib/kexts.nix`
- PureDarwin kernel-collection handbook:
  https://puredarwin.org/handbook/images/kernel-collections.html
- PureDarwin x86_64 target:
  https://puredarwin.org/handbook/targets/x86_64.html
- PureDarwin driver handbook:
  https://puredarwin.org/handbook/drivers.html

We can use its architecture and driver categories as a checklist. Before
using any source, header, or binary, record its exact upstream revision,
license, ABI expectations, and whether it is compatible with XNU 11417.

For the current ACPI blocker, two archival Apple OSS source drops are now
pinned separately: IOACPIFamily-8 (2008, APSL 1.1) and AppleAPIC-13 (2008,
APSL 2.0). Both now compile into x86_64 KEXT bundles with the XNU 11417.121.6
SDK, but they have not been loaded and the old KPI metadata still needs runtime
validation. IOACPIFamily is an abstract ACPI family layer, not a concrete PC
platform expert. A separate compile-only probe now targets PureDarwin's
x86_64-adapted AppleI386GenericPlatform expert at commit
37aa1bf7ac26b17fa62f9d4c22433b0975fba8a0. It matches the ACPI provider and
provides a basic generic PC platform/boot-CPU layer, but it does not evaluate
AML or provide full ACPI device enumeration. PureDarwin's fuller
PDACPIPlatformExpert remains a reference for a source-level port from XNU 12377
to 11417. See [ACPI platform expert bring-up](ACPI_PLATFORM_EXPERT_BRINGUP.md).
Prefer source-built kexts against the exact DebXNU XNU revision and matching
headers. If the 11417 ecosystem is too incomplete, make an explicit decision
to move the kernel baseline to XNU 12377 rather than mixing generations.

## Boot-collection layers

The boot collection must contain the drivers needed to reach and mount the
root filesystem, plus any platform or security components required by the
pinned kernel. The actual bundle set and link order must be determined from
the matching XNU/kext sources and tested on the selected QEMU machine.

| Layer | Candidate components / capabilities | Initial validation |
|---|---|---|
| Platform and ACPI | ACPI family, platform expert, ACPI table and device enumeration | ACPI tables parsed; CPUs and PCI root complexes enumerated |
| Interrupts and PCI | Local APIC / IOAPIC support, PCI family and bus enumeration | PCI devices appear with stable IDs and resources |
| Storage | AHCI/SATA or NVMe controller, block storage family | QEMU boot disk enumerates and reads sectors |
| Filesystem | ext4 for the root partition; FAT for the EFI system partition | Root volume mounts read/write and survives a reboot |
| USB and input | USB host controllers, HID, keyboard/mouse or PS/2 | Console input works from a QEMU keyboard |
| Console and framebuffer | GOP framebuffer and serial console | Boot logs remain visible; text console is usable |
| Security / kernel services | Required crypto, pthread, AMFI/sandbox or equivalent pieces for the target release | Kernel collection links and early initialization completes |
| Networking (later) | IONetworkingFamily plus a matching virtual NIC driver | DHCP and basic packet exchange after root mount |

The current PureDarwin x86_64 manifest includes examples such as
`IOACPIFamily`, `IOPCIFamily`, `AppleAPIC`, `IOStorageFamily`,
`IONVMEFamily`, `IOATAFamily`, `ext4`, `msdosfs`, `IOHIDFamily`,
`IOUSBFamily`, `IOGraphicsFamily`, `IOGOPFramebuffer`,
`IONetworkingFamily`, and virtual-device drivers. It also includes
PureDarwin-specific extensions such as `PDACPIPlatform`, `RavynAHCIPort`,
and `RavynXHCIPort`. These are names from its current XNU 12377 system, not a
claim that those exact bundles exist or work with XNU 11417.

## QEMU bring-up profile

Keep the first integration target deterministic and minimal:

- Machine: QEMU `q35` with OVMF UEFI.
- CPU: x86_64 with the baseline features required by the pinned XNU build.
- RAM: 4 GiB initially.
- Firmware console: COM1 serial plus UEFI GOP where available.
- Storage: one simple virtual disk and a single filesystem format supported
  by the first matching storage/filesystem kext set.
- Networking: omit until the root disk and console work.

For each test, preserve the exact QEMU command, firmware version, machine
configuration, XNU and collection hashes, boot arguments, serial log, and
QEMU debug log. A test must distinguish:

1. loader validation failed;
2. loader reached the XNU entry handoff;
3. XNU emitted its startup banner;
4. XNU panicked, including the first panic line and backtrace;
5. XNU completed platform and device initialization;
6. root filesystem mounted;
7. init started and a shell prompt appeared.

Do not collapse these states into one generic “boot passed” result.

## Minimum root filesystem

The existing `debxnu-base-files` package is data-only. After XNU reaches a
stable root-mount path, the target needs, at minimum:

- `/sbin/init` or a deliberately selected Darwin-compatible launchd path;
- `/bin/sh` or another native shell;
- a matching `libSystem` / libc and required compiler runtime;
- `/etc` service, user, group, host, network, and mount configuration;
- `/dev`, `/proc` and `/sys` policies appropriate to the chosen XNU
  interfaces (do not assume Linux pseudo-filesystems exist);
- native system utilities and a way to start/stop services;
- a package database, install/upgrade scripts, dependency policy, and rollback.

Debian's `.deb` container format and package metadata can be reused, but
Linux ELF executables, glibc binaries, systemd units, and Linux kernel
interfaces are not made compatible by unpacking a Debian root filesystem.
The initial package architecture should identify the DebXNU/Darwin ABI and
reject ordinary Linux binaries unless a separately designed compatibility
layer exists.

## Milestones and acceptance criteria

- [x] Confirm XNU 11417 reaches the Darwin 24.5.0 startup banner with
      the kernel-only collection in QEMU; preserve the first panic and logs.
- [x] Build-probe archival IOACPIFamily-8 and AppleAPIC-13; both produced
      x86_64 KEXT bundles against the XNU 11417 SDK. Runtime compatibility
      and KPI declarations remain unverified.
- [ ] Compile-probe the PureDarwin x86_64 AppleI386GenericPlatform source
      against XNU 11417, then determine whether it can be linked and run as a
      limited QEMU platform expert.
- [ ] Port and build a properly licensed XNU-11417-compatible full ACPI
      `IOPlatformExpert`; the current IOKit panic is
      `Unable to find driver for this platform: "ACPI"`.
- [ ] Verify platform, APIC/IOAPIC, PCI root-bridge and device-resource
      initialization after the real platform expert is selected.
- [ ] Decide whether to retain XNU 11417 or move to a matching newer XNU and
      driver baseline; do not mix KEXT generations.
- [ ] Identify and build the minimum PCI, storage, and filesystem KEXT set
      for the selected QEMU profile.
- [ ] Build a complete boot kernel collection and validate every fileset
      member, link order, dependencies, symbols, fixups, and hashes.
- [ ] Reach root filesystem mount in QEMU and demonstrate read/write access.
- [ ] Start a native init and shell; demonstrate basic commands and clean
      shutdown/reboot.
- [ ] Add package-management and update tests only after the native runtime
      is stable.
- [ ] Port the same validated configuration to the physical PC only after
      repeatable QEMU boots and a separate recovery plan.

The target remains a Debian-inspired Darwin system. The Debian package
workflow is a userspace packaging choice; it is not the kernel ABI.
