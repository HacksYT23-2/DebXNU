# HP Pavilion I2C implementation

## Target hardware and evidence

The initial laptop target is the HP Pavilion Gaming 15-dk0xxx. The supplied live inventory identifies Intel Serial IO I2C Controller #0 at PCI `00:15.0`, vendor/device `8086:a368`, with Linux driver `intel-lpss`.

The active touchpad is `ELAN0710:01` (`04F3:30ED`) at ACPI path `\\_SB.PCI0.I2C0.TPAD`, I2C address `0x15`, 400 kHz. Its DSDT active `_CRS` returns the I2C resource plus `SBFI`, an `Interrupt()` descriptor for IRQ value 74. Linux reports the device on IRQ 74 in the `IR-IO-APIC` domain with `fasteoi` handling. The alternative `SBFG` GPIO descriptor (pin 50) is not selected by the active `_CRS` return path.

The OEM DSDT's active \`TPAD\` device also provides the HID-over-I2C descriptor register through \`_DSM\` UUID \`3cdff6f7-4267-4555-ad05-b30a3d8938de\`. Its function-support query returns bitmap \`0x03\`; function 1 returns \`HID2\`. The selected \`TPID\` row is \`{ 0xFE, 0x15, One, "ELAN0710", "PNP0C50" }\`, and \`TPAD._CRS\` copies row element 2 into \`HID2\`. Therefore the descriptor register address is \`0x0001\`. The actual 30-byte HID descriptor has not yet been read from the laptop.

The machine-specific facts are also captured in `config/platforms/hp-pavilion-gaming-15-dk0xxx.json`. Validate it using `make test-hp-platform-profile`.

## Upstream implementation reference

The upstream [VoodooI2C](https://github.com/VoodooI2C/VoodooI2C) project lists PCI ID `pci8086,a368` among its supported Intel LPSS DesignWare I2C controllers and supports I2C-HID and ELAN device classes. The audited source reference is commit:

```
f8371ef39a1fe581cb85382a09315df359f0bd14
```

VoodooI2C is GPL-3.0. Its code is **not copied** into the MIT-licensed DebXNU core. Any future reuse or port must remain a separately attributed/licensed component and preserve its license obligations. This upstream support list is evidence of a viable controller family, not proof that the exact source builds or runs on DebXNU's XNU 11417 kernel.

Reference areas include the PCI controller, generic controller, DesignWare transfer engine, ACPI resource parser, GPIO dependency, and I2C-HID satellite. The current upstream PCI controller performs PCI power-state changes, enables bus mastering and memory decode, and performs an LPSS reset write. Those steps are deliberately excluded from DebXNU's first-stage probe until the platform's ownership, power, and reset requirements are independently validated.

## Implemented in this change

### DesignWare read-only component decoder

`drivers/i2c/designware/dw_i2c_readonly.c` decodes the DesignWare component identification values already read by a caller. It validates the component signature `0x44570140` and extracts TX/RX FIFO depths from `COMP_PARAM_1`. It performs no MMIO and has no device side effects.

Run `make test-dw-i2c-readonly` for four portable host-side tests.

### Intel LPSS read-only KEXT probe

`drivers/intel-lpss/DebXNUIntelLPSSProbe.cpp` is a small XNU KEXT that matches only PCI `8086:a368`. It checks BAR0 availability and reads the DesignWare component type, version and parameter registers through IOPCIFamily's read accessors. It does not write PCI configuration space, enable bus mastering, alter the device power state, reset the LPSS block, enable interrupts, or start I2C transfers.

The KEXT is built as an x86_64 `MH_BUNDLE` for the existing kernel-collection builder. It is included in the CI build artifact but is **not added to the default boot collection**. Collection inclusion requires the explicit `INCLUDE_HP_I2C_PROBE=1` option. That keeps the first probe opt-in and avoids claiming safe driver ownership during early platform bring-up.

This probe only verifies that the expected hardware component is visible. It does not yet drive the bus or publish I2C client devices.

### ACPI resource parser and _CRS probe

The portable parser in \`drivers/acpi/acpi_resource_parser.c\` handles binary resource-template data returned by \`IOACPIPlatformDevice::evaluateObject("_CRS")\`. It extracts I2C SerialBus resources and Extended Interrupt resources, skips other well-formed descriptors (including SPI/UART SerialBus variants), validates bounds and descriptor lengths, and requires an EndTag. It does not execute AML or access hardware itself.

Run \`make test-acpi-resources\` for the host-side descriptor fixture and malformed-input tests. The fixture matches the observed HP I2C address \`0x15\`, 400 kHz speed, and interrupt value \`0x4a\`.

\`drivers/acpi/DebXNUHPACPIResourceProbe.cpp\` is an opt-in XNU KEXT matching the ACPI HID \`ELAN0710\`. It evaluates that device's \`_CRS\` method, parses the returned \`OSData\`, and logs the discovered I2C and interrupt resources. It performs no controller register writes or I2C transfers. Evaluating an ACPI method still invokes firmware AML, so the probe is intentionally excluded from the default boot collection.

The optional collection flag \`INCLUDE_HP_I2C_PROBE=1\` now adds both the Intel LPSS component probe and the ELAN0710 ACPI resource probe. With the flag unset (the default), the boot collection remains unchanged.

### HID-over-I2C descriptor decoder

The pure-C decoder in \`drivers/hid/i2c_hid/i2c_hid_descriptor.c\` validates and decodes the 30-byte HID-over-I2C device descriptor. It records the report/input/output/command/data register addresses, transfer lengths, protocol version, and vendor/product/version IDs.

The protocol layout is referenced from Linux's public HID-over-I2C header; no Linux or GPL driver implementation is copied into DebXNU. The current decoder does not access the bus or fetch the descriptor from the physical ELAN device. The regression fixture uses the known ELAN vendor/product IDs synthetically; the physical descriptor contents remain unobserved.

Run \`make test-i2c-hid-descriptor\` for ten host-side tests covering valid field decoding, optional output support, size/version errors, invalid registers, transfer bounds, and null arguments.

### HID-over-I2C command and report framing

The helper in \`drivers/hid/i2c_hid/i2c_hid_transport.c\` builds protocol command bytes from the parsed HID descriptor and validates length-prefixed input-report packets. It handles the command register prefix, short/extended report IDs, GET_REPORT's data-register suffix, SET_POWER ON/SLEEP, and bounds-checked report extraction.

This is still a pure encoder/decoder layer. It does not read or write the I2C bus, schedule commands, manage reset completion, or feed HID reports into IOHIDFamily. Run \`make test-i2c-hid-transport\` for ten protocol framing tests.

## Remaining driver work

The full native stack is intentionally split into testable layers:

1. ACPI namespace and resource discovery, including the active I2C serial-bus descriptor and interrupt descriptor. Preserve the distinction between the active `SBFI` interrupt and the unused `SBFG` GPIO resource.
2. PCI/LPSS resource ownership, BAR mapping and documented reset/power sequencing for the Cannon Lake controller.
3. DesignWare controller initialization, timing configuration, FIFO handling, transfer state machine, abort recovery, timeouts, and interrupt service routine.
4. ACPI interrupt-to-XNU interrupt-source routing. Linux IRQ 74 is evidence for this platform; it is not assumed to be a universal GSI or hard-coded across machines.
5. I2C-HID transport: descriptor retrieval, reset/enable, input report reads, power management and wake.
6. ELAN HID report descriptor parsing and multitouch input publication.
7. Suspend/resume, GPIO and wake testing on the laptop.

No stage should be marked complete until it has a reproducible test or actual target-hardware evidence. In particular, a compile-only KEXT is not proof of runtime compatibility or a working touchpad.
