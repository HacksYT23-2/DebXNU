# ACPI platform expert bring-up blocker

## Observed state

The XNU 11417.121.6 x86_64 DEVELOPMENT kernel is built, wrapped in a kernel-only `MH_FILESET`, and entered by the UEFI loader under QEMU/OVMF. In the latest captured QEMU run (GitHub Actions run #56, `49361678442`), XNU prints the Darwin 24.5.0 banner, completes substantial VM/zone bootstrap and EFI runtime initialization, and reaches IOKit service matching.

The explicitly enabled QEMU-only early-PRNG fallback runs. The previous null `read_random()` function-pointer failure is passed. XNU then panics:

```text
Unable to find driver for this platform: "ACPI". @IOPlatformExpert.cpp:2352
```

The panic stack begins at `IOPanicPlatform::start`, then passes through `IOService::startCandidate`, `probeCandidates`, and `doServiceMatch`. The collection contains only `com.apple.kernel`, with no boot-time KEXTs. The serial and QEMU logs from this run are preserved in the bring-up kit's `logs/ci-run-56-acpi-platform-panic/` directory.

The old smoke-test workflow for run #56 reported success because its acceptance test did not fail when a panic appeared after the kernel-jump marker. That result must not be called a successful boot. The QEMU test script has since been corrected to fail on panic, trap, triple-fault, or reboot markers; the next strict CI run must use that criterion.

## XNU source behavior

In the pinned XNU source, `IOPanicPlatform` is a kernel-internal fallback class. Its `start()` method panics with the platform name when no legitimate platform expert starts. The source location is:

- [IOPlatformExpert.cpp, IOPanicPlatform implementation (lines 2324–2355)](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/iokit/Kernel/IOPlatformExpert.cpp#L2324-L2355)

The built-in kernel configuration table registers this fallback for `IOPlatformExpertDevice` with a probe score of zero:

- [KernelConfigTables.cpp, IOPanicPlatform match record (lines 35–47)](https://github.com/apple-oss-distributions/xnu/blob/a1e26a70f38d1d7daa7b49b258e2f8538ad81650/iokit/KernelConfigTables.cpp#L35-L47)

A real, compatible platform expert must match the platform provider at a higher score and supply the platform behavior expected by XNU and IOKit. Renaming the provider, adding only an ACPI device-tree node, or suppressing the panic does not implement a platform expert.

## Required next component

DebXNU needs a properly licensed x86_64 ACPI/platform expert that is compatible with this exact XNU 11417.121.6 source and SDK family. That component must handle ACPI table discovery and platform/device enumeration and provide the IOPlatformExpert services required by the kernel and other drivers. It must be tested with the matching APIC/interrupt and PCI path; these cannot be assumed to work merely because UEFI supplied ACPI tables.

The public Apple OSS XNU source tree does not provide a complete AppleACPIPlatform KEXT source tree. Archived PureDarwin developer documentation historically described Apple's Intel AppleACPIPlatform KEXT as binary-only:

- [Archived PureDarwin Platform Expert documentation](https://github.com/PureDarwin/puredarwin.github.io/blob/006b153bce0c65c2788c863bea4e448787fccd00/src/archive/developers/Platform-Expert.md)

That historical reference is not a substitute for verifying the license and ABI of any proposed component. Do not copy or redistribute proprietary Apple binaries without explicit rights, and do not mix an arbitrary binary from a different macOS/XNU generation into this kernel.

## Archival source investigation (2026-12-14)

Two additional Apple OSS source drops have now been pinned for build experiments:

- `IOACPIFamily-8`, commit `cc036fa50c532d2ef738cf2a9c13f3ff00fb5b1f`, imported in December 2008. Its sources are under APSL 1.1. It supplies the ACPI family/device interfaces and an **abstract** `IOACPIPlatformExpert`; it does not supply the concrete x86 PC platform expert required to claim this panic is fixed.
- `AppleAPIC-13`, commit `ee02d889bba858bca824daa9e0f66d9772f3b140`, imported in March 2008. Its sources are under APSL 2.0. It supplies the x86 local-APIC, IOAPIC and legacy PIC interrupt-controller kext sources; it is a dependency candidate, not an ACPI table parser or platform expert.

Both repositories are now in the separate legacy-source portion of `config/xnu-kext-sources.tsv`, with compile probes in `config/xnu-kext-build-targets.tsv`. Their source pins are immutable. They are not part of the macOS 15.5 release-matched source set, and their old bundle metadata advertises older KPI versions. A successful source compile alone would still not prove that their runtime interfaces, symbols, interrupt behavior, or kernel-collection linkage are compatible with XNU 11417.

A promising modern reference is PureDarwin commit `37aa1bf7ac26b17fa62f9d4c22433b0975fba8a0`. Its `PDACPIPlatformExpert` implements a real ACPI-derived x86 platform expert using IOACPIFamily and uACPI (uACPI revision `686a9a52d9ad72690406d7cada82801377d5e2fa`, MIT). The platform source includes Apple-derived APSL 2.0 portions and PureDarwin modifications. However, that PureDarwin tree targets XNU 12377, not DebXNU's XNU 11417. Its use of XNU-private IOKit, interrupt-controller and CPU interfaces must be ported and compiled against the pinned 11417 headers before any code is admitted to the boot collection. Its sources are a porting reference only at this stage; no PureDarwin binaries are copied into DebXNU.

The next source task is therefore to build-probe the two archival Apple components, compare the PureDarwin platform implementation's API use with XNU 11417, and port the real platform expert plus its interrupt/CPU dependencies. The `IOPanicPlatform` fallback remains untouched.

## XNU 11417 source-build results and generic platform probe

The latest Apple OSS KEXT source matrix (run #8, commit `64cb4b998b`) attempted 13 targets using the XNU 11417.121.6 headers. Five produced x86_64 KEXT bundles:

- `IOACPIFamily` (archival `IOACPIFamily-8`)
- `AppleAPIC` (archival `AppleAPIC-13`)
- `IOATAFamily`
- `HFSEncodings`
- `msdosfs`

The other eight failed. The build logs show a mix of missing build-host tools/private interfaces and genuine source/API mismatches; those failures are tracked separately. The two archival platform bundles have **not** been loaded by XNU and their old `OSBundleLibraries` KPI declarations do not prove runtime compatibility. They are not in the current kernel-only collection.

A source-level x86_64 generic platform expert is now being compile-probed from PureDarwin revision `37aa1bf7ac26b17fa62f9d4c22433b0975fba8a0`, with no binaries copied. Relevant files are `AppleI386PlatformExpert.cpp`, `AppleI386CPU.cpp`, and their headers under `src/Kernel/Extensions/AppleI386GenericPlatform`; the source is APSL 2.0 with PureDarwin modification notices. Its Info.plist matches `IOPlatformExpertDevice` with `IONameMatch=ACPI`. Its implementation initializes one boot CPU, sets up generic platform and PCI/interrupt nubs, and reads ACPI FADT data for the power-off path.

This generic expert is a limited early PC platform implementation, **not a full ACPI subsystem**: it does not evaluate AML or enumerate all ACPI-described devices. The compile-only probe against the exact XNU 11417.121.6 public/private headers is tracked in `.github/workflows/xnu-platform-expert-probe.yml`; compile success will not by itself prove a valid KEXT bundle or successful runtime selection. The fuller PureDarwin `PDACPIPlatformExpert` plus uACPI remains the next porting reference, but that code currently targets XNU 12377 and must be adapted to 11417.

## Do not mask the platform panic

Do not remove `IOPanicPlatform`, change its panic into a successful return, or add an empty/fake platform expert to make the boot log look better. The platform expert is a real hardware-abstraction layer. Bypassing the fallback would conceal a missing prerequisite and likely cause later failures in interrupts, timers, power management, PCI, device enumeration, or storage.

The emulator-only `debxnu_no_corecrypto=1` PRNG workaround is unrelated to this platform issue. It exists only to continue early TCG bring-up and is not production cryptography or entropy.

## Acceptance sequence

1. Build the ACPI/platform expert and its dependencies from source against the exact XNU 11417.121.6 headers and SDK, with documented licenses and source revisions.
2. Add the bundle(s) to a complete kernel collection; validate bundle identifiers, dependencies, link order, symbols, fixups, and hashes.
3. Boot q35/OVMF and verify that IOKit starts the real platform expert instead of `IOPanicPlatform`.
4. Verify ACPI tables, CPUs, APIC/IOAPIC, PCI root bridges, and device resources are enumerated correctly.
5. Add matching virtual storage and filesystem drivers; mount a test root filesystem read/write.
6. Add USB/input and usable console support, then begin the Darwin-native userspace work.

The current kernel-only collection does not meet these acceptance criteria and is not a bootable operating system.
