# HP Pavilion Gaming 15-dk0xxx — OpenCore Hardware Reference

## Purpose

This document records hardware and firmware clues from the custom OpenCore EFI supplied for the HP Pavilion Gaming 15-dk0xxx. It is a **reference for DebXNU platform bring-up**, not a proposal to copy the OpenCore configuration or load its macOS kexts into DebXNU.

Source inspected: [HacksYT23-2/HP-Pavilion-Gaming-15-dk0xxx-Hackintosh](https://github.com/HacksYT23-2/HP-Pavilion-Gaming-15-dk0xxx-Hackintosh), archive `EFI.zip` on the `main` branch. The inspected archive SHA-256 was:

```
93f534a6e2f006de38015114c45f50f91fd6c956816283d14157b5c98d9b0957
```

Only the ZIP contents were inspected. EFI executables and kext binaries were not run. SMBIOS serial number, MLB, ROM, and UUID values are intentionally omitted.

## Platform information visible in the supplied configuration

The repository README identifies this target configuration as:

| Component | Reported configuration |
|---|---|
| CPU | Intel Core i5-9300H (Coffee Lake-H) |
| Integrated graphics | Intel UHD Graphics 630 |
| Discrete graphics | NVIDIA GTX 1050; disabled for macOS |
| Memory | 16 GB |
| Storage | 500 GB Samsung SSD |

The OpenCore `PlatformInfo` identifies the macOS persona as `MacBookPro15,2`. This is an SMBIOS compatibility identity, not the HP system's hardware model.

### PCI device-property paths

The supplied `config.plist` contains these relevant paths and properties:

- `PciRoot(0x0)/Pci(0x2,0x0)`: integrated graphics properties. `AAPL,ig-platform-id` is encoded as `09 00 A5 3E` (the README describes this as `0x3EA50009`); `device-id` is spoofed to `0x3E9B`. The configuration also supplies framebuffer and backlight-related properties.
- `PciRoot(0x0)/Pci(0x1,0x0)/Pci(0x0,0x0)`: a device is marked disabled. This corresponds to the README's disabled discrete-GPU setup, but the actual PCI vendor/device ID is not included in the archive.
- `PciRoot(0x0)/Pci(0x1F,0x3)`: audio properties with `layout-id` 11.
- Two additional PCI paths are marked `built-in`; without an IORegistry or PCI inventory, this document does not assign device names to those paths.

The boot arguments include `-wegnoegpu` and `-igfxblr`, among other macOS-specific debugging and compatibility arguments. These are not DebXNU boot arguments.

## OpenCore ACPI table inventory

The archive contains ten AML SSDTs. Seven are enabled in `ACPI -> Add`:

| Table | Enabled | Observed role / reference |
|---|---:|---|
| `SSDT-AWAC.aml` | Yes | Table named for AWAC handling; requires comparison with the platform's original ACPI namespace before any port. |
| `SSDT-EC-USBX-LAPTOP.aml` | Yes | Adds laptop embedded-controller / USBX compatibility objects under the configured ACPI paths. |
| `SSDT-PLUG-DRTNIA.aml` | Yes | Adds CPU `plugin-type` properties through several possible CPU namespace paths. The actual matched CPU path must be confirmed against the firmware DSDT. |
| `SSDT-USB-Reset.aml` | Yes | Defines a Darwin-conditional `_STA` override for the XHC/RHUB namespace; the AML returns zero for Darwin and `0x0F` otherwise, effectively hiding that namespace on macOS. Its platform effect must be checked against the original DSDT. |
| `SSDT-XOSI.aml` | Yes | Implements an `XOSI` method that changes the result of Windows `_OSI` queries when the OS reports Darwin. |
| `SSDT-PNLF-CFL.aml` | Yes | Creates a PNLF backlight-control device beneath the integrated graphics path. |
| `SSDT-GPRW.aml` | Yes | Supplies a `GPRW` wrapper; the config also renames the original `GPRW` method to `XPRW`. |

Three other AML files are present but not enabled by `ACPI -> Add`:

- `SSDT-Backlight.aml`
- `SSDT-PNLF.aml`
- `SSDT-PS2K.aml`

Every AML table's declared length matched its file size and every ACPI table checksum summed to zero. This is a basic header/checksum check only; the tables have not been fully disassembled or semantically validated with ACPICA.

The archive does **not** include the machine's original DSDT or a complete firmware ACPI dump. The custom SSDTs are not a replacement for those tables.

### ACPI patches in `config.plist`

- Replace `_OSI` with `XOSI` (enabled).
- Rename `GPRW` to `XPRW` (enabled).

These are macOS/OpenCore compatibility interventions. DebXNU should first load and preserve the firmware-provided ACPI namespace, then implement the required native XNU ACPI behavior. Do not globally spoof Windows or Darwin OSI behavior just because this EFI does so for macOS.

## Input, I2C, USB, and other device clues

### I2C and input

Enabled kext entries include:

- `VoodooI2C`
- `VoodooI2CHID`
- `VoodooPS2Controller`

`VoodooI2CELAN.kext` is present in the archive but its OpenCore `Kernel -> Add -> Enabled` value is **false**. The README says the trackpad is ELAN I2C and mentions VoodooI2CELAN, so the README and active config do not agree on which ELAN-specific driver is loaded. Do not treat the ELAN driver as active without runtime evidence.

The OpenCore configuration alone does not establish which I2C controller PCI ID or ACPI HID/CID is present at runtime.

### USB map

The enabled `UTBMap.kext` USBToolBox personality is named `XHC`. It sets `port-count` to 20 and defines ten named ports:

- HS01–HS06
- SS01–SS04

The per-port connector values are retained in the original kext map, but this document does not infer physical connector placement from those values. A map is useful as a clue; actual USB topology should be confirmed against the machine.

### Other kext families present

The active list includes AppleALC, AirportItlwm, IntelBluetoothFirmware, IntelBTPatcher, RealtekRTL8111, RealtekCardReader, NVMeFix, VirtualSMC, SMCBatteryManager, SMCProcessor, CPUFriend, ECEnabler, and other macOS-specific support bundles.

These names identify which macOS subsystems the EFI has been configured to support. They do **not** establish that the binaries are suitable for DebXNU or Linux. DebXNU needs native XNU-compatible drivers, and where appropriate should use the corresponding open-source implementation or a deliberate source port rather than copying prebuilt EFI kexts.

## What this reference tells DebXNU to investigate

1. **ACPI platform expert first.** DebXNU's existing QEMU bring-up reaches IOKit and then panics because a usable ACPI platform expert is missing. The laptop is an eventual hardware target, but its ACPI quirks do not remove the need for a correct platform expert.
2. **Capture the original firmware tables.** Obtain the actual DSDT and all firmware SSDTs, plus FADT, MADT, MCFG, HPET, and DMAR when present. Compare the original namespace with the OpenCore SSDTs to identify what the custom tables are compensating for.
3. **Capture real hardware IDs and topology.** Obtain PCI vendor/device IDs, bridge topology, USB controller/port topology, I2C controller IDs, I2C HID ACPI IDs, audio codec ID, network controller IDs, and storage controller details from a live system.
4. **Keep graphics separate from basic boot.** The UHD 630 framebuffer properties are macOS-specific. First establish reliable CPU, APIC, timer, memory, PCI, and ACPI initialization; graphics acceleration is a later milestone.
5. **Treat the discrete GPU as an optional device.** The Hackintosh setup disables the GTX 1050. That is a useful known-good configuration clue, not proof that the device is electrically absent or that DebXNU must permanently disable it.

## Missing evidence / next diagnostic inputs

The following are not present in this archive and must not be guessed:

- Original OEM DSDT and complete firmware ACPI table set.
- Runtime IORegistry output or a Linux PCI inventory.
- Exact PCI IDs for the I2C controller, Wi-Fi, Bluetooth, Ethernet, audio codec, NVMe controller, and USB host controller.
- Exact ELAN device ACPI HID/CID and the runtime driver actually attached to it.
- Verified mapping between logical USB port names and physical laptop ports.

This document intentionally records only configuration evidence and explicit unknowns. It does not claim that the supplied EFI proves DebXNU compatibility or that the laptop is currently supported.


## Linux firmware and hardware capture

A live Linux inventory and raw `acpidump -b` capture were supplied in `debxnu-hardware-report.tar.gz`. The archive was inspected in place; the original DSDT/SSDT binaries and full PCI dump are not copied into this public repository.

### Firmware table inventory

The capture contains:

- One OEM DSDT: 266,756 bytes, revision 2, OEM ID `HPQOEM`, OEM table ID `85FA`.
- 23 OEM SSDTs, including separate CPU power-management tables with OEM table IDs such as `Cpu0Cst`, `Cpu0Ist`, `Cpu0Psd`, `Cpu0Hwp`, `HwpLvt`, `ApIst`, `ApHwp`, `ApPsd`, and `ApCst`.
- FADT (`FACP`), FACS, MADT (`APIC`), DMAR, MCFG, HPET, LPIT, ECDT, DBG2, DBGP, BGRT, FPDT, WSMT, and additional OEM/platform tables.

All standard ACPI SDT headers examined had lengths matching their files and valid zero-sum checksums. FACS is a different ACPI structure and is not validated with the ordinary SDT checksum rule. This is a header-level integrity check, not a semantic AML validation.

The MADT reports:
- Local APIC MMIO base `0xFEE00000`.
- I/O APIC MMIO base `0xFEC00000`, GSI base 0.
- Eight enabled processor Local APIC entries and eight disabled entries.
- Two interrupt-source override entries (legacy IRQ 0 to GSI 2, and IRQ 9 to GSI 9).

The MCFG table describes PCI segment 0, buses 0–255, with ECAM base `0xE0000000`.

The DMAR table is present. Its captured structures include two DRHD units and two RMRR regions. The raw capture should be used for any future detailed DMA-remapping analysis; these structures are not a substitute for testing VT-d behavior.

### Live PCI device IDs

The supplied `lspci -nnvv` output identifies these important devices:

| PCI address | Device | Vendor:device | Linux driver in use |
|---|---|---|---|
| `00:02.0` | Intel UHD Graphics 630 | `8086:3e9b` | `i915` |
| `00:14.0` | Intel Cannon Lake xHCI USB 3.1 controller | `8086:a36d` | `xhci_hcd` |
| `00:15.0` | Intel Cannon Lake Serial IO I2C Controller #0 | `8086:a368` | `intel-lpss` |
| `00:1f.0` | Intel HM370 LPC/eSPI controller | `8086:a30d` | platform-managed |
| `00:1f.3` | Intel Cannon Lake PCH cAVS audio | `8086:a348` | `snd_hda_intel` |
| `00:1f.4` | Intel SMBus controller | `8086:a323` | `i801_smbus` |
| `00:1f.5` | Intel SPI controller | `8086:a324` | `intel-spi` |
| `01:00.0` | NVIDIA GeForce GTX 1050 3 GB Max-Q (GP107M) | `10de:1c91` | `nvidia` |
| `01:00.1` | NVIDIA HDMI/DP audio function | `10de:0fb9` | `snd_hda_intel` |
| `02:00.0` | Samsung SM951/PM951 NVMe controller | `144d:a802` | `nvme` |
| `03:00.0` | Realtek RTL8111/8168 Ethernet | `10ec:8168` | `r8169` |
| `04:00.0` | Alcor Micro AU6625 card reader | `1aea:6625` | `alcor_pci` |
| `05:00.0` | Intel Wireless-AC 9260 | `8086:2526` | `iwlwifi` |

This confirms that the NVIDIA GPU is physically present and initialized by Linux even though the supplied OpenCore configuration disables it for macOS. It should be treated as an optional device in the initial DebXNU bring-up, not as absent hardware.

The PCI inventory also confirms that I2C Controller #0 is at `00:15.0` and is bound to the Linux `intel-lpss` driver. This gives the I2C investigation a concrete PCI function to correlate with the ACPI namespace.

### USB snapshot

The point-in-time `lsusb -tv` output reports an xHCI USB 2 root hub with 16 ports and an xHCI SuperSpeed root hub with 8 ports. The currently attached USB devices include a Quanta `0408:5300` webcam and Intel Bluetooth `8087:0025`. This snapshot does not prove the complete physical connector map or all possible port assignments.

### Touchpad HID candidates in the OEM DSDT

The raw DSDT contains conditional AML string constants for `ELAN0710`, `ELAN2097`, and `SYNA2393` in touchpad-related namespace code. These strings are useful candidates, but a raw byte search cannot establish which branch evaluates active on this firmware. The exact active HID/CID and its parent I2C controller path remain unconfirmed until the DSDT is disassembled and correlated with the live Linux input-device binding.

### Sensitive ACPI table handling

The capture also includes an ACPI `MSDM` table. Its payload was deliberately not inspected or copied into this repository because MSDM can contain an OEM Windows product key. Keep the original hardware report private; do not publish the archive or its MSDM table.

## Updated platform bring-up priorities

1. Build a reproducible AML disassembly/namespace report for the OEM DSDT and 23 SSDTs, preserving the original firmware tables unchanged.
2. Correlate the DSDT's I2C controller devices with PCI function `00:15.0` (`8086:a368`) and resolve the active touchpad HID from the live input stack.
3. Implement/validate the ACPI platform expert, MADT/APIC discovery, timer setup, and PCI configuration-space enumeration before attempting graphics or peripheral drivers.
4. Treat DMAR/VT-d setup as a separate milestone; the presence of the DMAR table alone does not mean DMA remapping is initialized by DebXNU.
5. Use the PCI IDs above as the first hardware compatibility matrix for this laptop, with the Linux driver names serving only as identification clues—not as drivers that can be loaded by XNU.


## OEM DSDT disassembly and active touchpad correlation

The supplied `dsdt.dsl` was correlated with `input-devices.txt` and `input-kernel.txt`. The active device is now identified:

- Linux input name: `ELAN0710:01 04F3:30ED Touchpad` (with a corresponding mouse interface).
- HID vendor/product: `04F3:30ED`.
- Linux parent path: `0000:00:15.0 / i2c_designware.0 / i2c-0 / i2c-ELAN0710:01`.
- Kernel driver: `hid-multitouch` over I2C HID.
- ACPI namespace: `\\_SB.PCI0.I2C0.TPAD`.
- DSDT `TPAD` I2C resource: 7-bit slave address `0x15`, controller `\\_SB.PCI0.I2C0`, bus speed `0x00061A80` (400,000 Hz).
- DSDT `TPAD` active `_CRS` interrupt resource: `SBFI` is an ACPI Interrupt descriptor for interrupt `0x4A` (decimal 74), level-triggered, active-high, exclusive-and-wake. The separately defined `SBFG` GPIO resource points to `\\_SB.PCI0.GPI0` pin `0x32` (decimal 50), but `_CRS` contains a literal `If (Zero)` branch around `SBFG`, so that GPIO descriptor is not selected by the active return path. Linux's supplied logs do not identify the routed interrupt number; runtime routing still needs correlation.

The same interrupt snapshot reports Linux IRQ 16 as `IR-IO-APIC 16-fasteoi`, shared by `idma64.0`, `i2c_designware.0`, and `i801_smbus`. This is a separate controller/platform interrupt grouping; it should not be confused with the ELAN touchpad's IRQ 74.

The uploaded `/proc/interrupts` output now provides a direct runtime correlation for that resource:

```
74: ... IR-IO-APIC 74-fasteoi ELAN0710:01
```

The active ACPI interrupt resource value `0x4A` (decimal 74) therefore matches Linux IRQ 74, and Linux reports it in the I/O-APIC domain with `fasteoi` handling attached to `ELAN0710:01`. The counter was 39,891 at capture time, confirming the interrupt was actively serviced. Strictly, `/proc/interrupts` displays Linux IRQ numbers; the matching value and IO-APIC domain are strong runtime evidence for the ACPI route, not a substitute for tracing the kernel's IRQ-domain mapping when implementing the native XNU route.

The same \`TPAD\` object also exposes the HID-over-I2C device descriptor register through the standard HID-I2C \`_DSM\` UUID \`3cdff6f7-4267-4555-ad05-b30a3d8938de\`:

- The selected \`TPID\` row is \`{ 0xFE, 0x15, One, "ELAN0710", "PNP0C50" }\`.
- The \`_CRS\` method copies row element 1 into the I2C slave address, so the selected address is \`0x15\`.
- The \`_CRS\` method copies row element 2 into \`HID2\`; the HID-I2C \`_DSM\` function 1 returns \`HID2\`, so the HID descriptor register address is \`0x0001\`.
- The \`_DSM\` function 0 query returns the one-byte function-support bitmap \`0x03\`, advertising functions 0 and 1.

This gives DebXNU the descriptor-register pointer needed for a first I2C-HID descriptor read. The 30-byte descriptor contents themselves have not yet been read from the physical device; our current descriptor test fixture remains synthetic.

The active \`TPAD._STA\` is selected by the firmware's \`TPDD\` state. Its DSDT branches return present for \`TPDD\` values 0 and 2, and absent for value 1. Linux's successful ELAN0710 enumeration confirms the device is present during the supplied capture, but the report does not expose the raw \`TPDD\` value.

The `TPAD` namespace object exposes a dynamic `_HID` method and a `_CID` method. Its `TPID` package contains the fallback row `"ELAN0710"` / `"PNP0C50"`; the runtime Linux device name and HID ID confirm that the active device is this ELAN HID-over-I2C path. This resolves the earlier candidates: `ELAN2097` and `SYNA2393` were conditional alternatives in other namespace methods, not the runtime device reported by Linux.

A separate `TPD0` object is scoped beneath `\\_SB.PCI0.I2C1` and its `_STA` method unconditionally returns zero in the disassembled DSDT. It is therefore not the active touchpad endpoint in this capture. Do not confuse that alternate/disabled I2C1 object with the active `I2C0.TPAD` device.

### Disassembly-log caveats

The uploaded `iasl.log` reports namespace-resolution diagnostics during the `-da` multi-table operation:

- Unresolved relative references `^^^WMID.WEI1`, `^^^WMID.WED1`, `^^GFX0.CLID`, and `^^WMID.BRTE`, with “Path has too many parent prefixes” / `AE_NOT_FOUND`.
- Repeated `AE_ALREADY_EXISTS` reports while resolving `\\_SB.PCI0.RP01.PXSX.TURP` (from `ssdt9.dat`) and `\\_SB.PTID` (from `ssdt8.dat`).

These are diagnostics from the disassembly/namespace-resolution run. They are not, by themselves, proof that the running firmware interpreter fails on those objects; in particular, the active I2C HID touchpad enumerates successfully under Linux. Retain the raw DSDT/SSDT binaries as the source of truth and do not patch firmware based only on these log messages. A separate DSDT pass with the SSDTs supplied as external resolution inputs is appropriate before treating unresolved method references or duplicate-name diagnostics as actual platform defects.

## DebXNU input-driver requirements from this capture

For this laptop profile, the first native input implementation needs to support:

1. Intel Serial IO I2C controller at PCI `00:15.0` (`8086:a368`), already identified by the platform inventory.
2. ACPI resource parsing for the `TPAD` I2C serial-bus descriptor and GPIO interrupt descriptor.
3. I2C HID enumeration for `ELAN0710:01`, HID ID `04F3:30ED`, compatible ID `PNP0C50`, I2C address `0x15`.
4. ACPI interrupt routing for the touchpad's active-high, level-triggered, wake-capable `SBFI` descriptor (`0x4A`); confirm the actual Linux IRQ/GSI mapping before implementation. The `GPI0` pin `0x32` resource is present in AML but is not selected by the current `_CRS` return path.
5. HID multitouch report parsing and input event delivery.

The OpenCore kext inventory remains a macOS implementation clue only. DebXNU must supply XNU-compatible code or a deliberate source port; the presence of VoodooI2C/VoodooI2CHID does not make those prebuilt bundles directly loadable.
