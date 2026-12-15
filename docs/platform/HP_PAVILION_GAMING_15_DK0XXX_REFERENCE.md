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
