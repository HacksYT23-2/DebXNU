# Apple OSS source set for XNU 11417

## Release match

Debxnu currently pins XNU commit
`a1e26a70f38d1d7daa7b49b258e2f8538ad81650`, which is XNU
`11417.121.6`. Apple's macOS 15.5 open-source release manifest
(`apple-open-source/macos`, commit
`a04e346b36616e006117c2d883e3d9cf97832821`) lists that exact XNU version.
The manifest also identifies the matching release versions for several
candidate IOKit families and filesystems.

This is the first source baseline worth trying before changing XNU versions.
Do not mix source/binary kexts from the newer PureDarwin XNU 12377 target into
the current XNU 11417 kernel.

## Pinned source repositories

The machine-readable manifest is
[`config/xnu-kext-sources.tsv`](../config/xnu-kext-sources.tsv). Its tags are
verified to resolve to the listed immutable commit IDs.

| Source project | macOS 15.5 release tag | Intended area |
|---|---|---|
| IOPCIFamily | `IOPCIFamily-681.120.3` | PCI bus / bridges |
| IOStorageFamily | `IOStorageFamily-323` | Storage framework |
| IOATAFamily | `IOATAFamily-264` | ATA family |
| IOATAPIProtocolTransport | `IOATAPIProtocolTransport-354` | ATAPI transport |
| IOHIDFamily | `IOHIDFamily-2115.100.21` | HID framework |
| IOGraphics | `IOGraphics-599` | Graphics family / IOBootFramebuffer sources |
| IONetworkingFamily | `IONetworkingFamily-185` | Network framework |
| IOAudioFamily | `IOAudioFamily-600.2` | Audio framework (later milestone) |
| hfs | `hfs-683.120.3` | HFS filesystem and tools |
| msdosfs | `msdosfs-747.120.3` | FAT filesystem and tools |
| IOACPIFamily | `IOACPIFamily-8` (archival, 2008) | ACPI family API and abstract platform-expert base |
| AppleAPIC | `AppleAPIC-13` (archival, 2008) | x86 local APIC, IOAPIC and legacy PIC interrupt controllers |

The two archival platform entries are **not** part of Apple's macOS 15.5 release manifest. They are pinned separately from Apple's official OSS repositories because no newer public source release was found during this bring-up. Their presence in this table means only that their source is fetched and build-probed; it does not establish ABI compatibility with XNU 11417. Their source dates to 2008 and their bundle metadata declares older KPI versions. The CI attempt is intended to expose concrete compile and link incompatibilities before any source is ported or bundled.

These are source checkouts, not built kernel extensions. The first candidates
for a bootable QEMU root path are storage, a suitable QEMU storage controller,
and a filesystem. HID and GOP framebuffer support are useful for console
interaction and visual diagnostics. Networking and audio are deliberately
later milestones.

## Fetch and verify

On a Debian/Ubuntu build host with Git installed:

```bash
bash scripts/fetch-xnu-kext-sources.sh
```

The script fetches the exact tag from each Apple OSS repository, verifies the
tag peels to the pinned 40-character commit, checks out that commit detached,
and writes `build/third_party/apple-oss-kexts/SOURCE_REVISION.txt`. It does
not modify the XNU checkout and it does not build or install any kext.

A matching GitHub Actions workflow checks these source pins and uploads the
provenance record. It is intentionally separate from the long-running XNU
build workflow, so pin verification does not restart the kernel compile.

## Build-system reality and missing platform pieces

Most Apple kext projects use Xcode project files and expect the matching
Kernel.framework headers, SDK, compiler, linker and signing/layout conventions.
The existing XNU workflow prepares a macOS SDK with XNU 11417 private headers;
the next step is to invoke each relevant Xcode target on that same macOS
runner, inspect the produced `.kext` bundle and validate its Mach-O type,
architecture, bundle identifier, dependencies and linked symbols before
passing it to `kc-builder`.

The macOS 15.5 top-level release manifest does not list separate releases for
`IOACPIFamily`, `AppleAPIC`, `IOUSBFamily`, `IONVMEFamily`, or an
`ext4.kext`. Their absence from this manifest is a real gap in the first
source set; it is not permission to silently substitute another OS version's
binaries. Those pieces need a separately sourced, licensed and ABI-reviewed
implementation, or a deliberate decision to change the kernel baseline.

The first QEMU profile should therefore be narrowed to the devices and storage
path actually covered by verified XNU 11417-compatible sources. Do not add a
QEMU AHCI/NVMe/USB device until the corresponding controller driver is built
and shown to match the device. A serial-only milestone can precede working
keyboard, graphical console, networking and audio.

## Acceptance criteria

- [x] Match the XNU 11417.121.6 source to Apple's macOS 15.5 OSS manifest.
- [x] Pin initial Apple OSS kext/filesystem repositories by tag and commit.
- [x] Fetch and verify the primary release-aligned pins in CI.
- [ ] Fetch and verify all twelve pinned repositories in CI, including the separately pinned archival IOACPIFamily and AppleAPIC sources.
- [ ] Enumerate available Xcode targets and build logs for each selected
      kext (including the two archival platform probes) on macOS using the
      same XNU 11417 SDK headers.
- [ ] Validate each produced kext bundle, dependency graph and symbol set.
- [ ] Build a boot collection with the minimum platform, storage and root
      filesystem support required by the chosen QEMU profile.
- [ ] Boot the collection and mount the root filesystem in QEMU.


## Probe-only Xcode build adaptations

The x86_64 source-build workflow may apply three narrowly scoped edits to
temporary copies of pinned upstream projects:

- IOStorageFamily: omit its optional iconcompiler resource-generation phase.
- IOATAPIProtocolTransport: omit the separate ATAPILogger host-tool dependency;
  it is not linked into the kernel-extension binary.
- IOGraphics: omit the LLDB macro syntax-check and dSYM-copy phase.

The immutable pinned source checkouts are never modified. The exact omissions
are recorded in `BUILD_PROBE_ADAPTATIONS.txt`. These changes are for source
compile validation only; they do not claim release packaging completeness or
runtime compatibility. The build also demotes only Clang's
`unknown-warning-option` diagnostic so old warning names remain usable with
newer compilers; substantive warnings and errors remain enabled.

The IOPCIFamily probe removes only BridgeOS availability annotations from
a temporary source copy. XNU 11417's AvailabilityInternal.h defines macOS,
iOS, tvOS and watchOS availability, but not BridgeOS. The macOS/iOS/watchOS/
tvOS availability annotations and all API declarations and runtime code are
retained. The number of stripped BridgeOS-only annotations is recorded in
BUILD_PROBE_ADAPTATIONS.txt.