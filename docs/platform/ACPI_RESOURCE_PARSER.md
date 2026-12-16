# DebXNU ACPI resource-template parser

The parser in \`drivers/acpi/acpi_resource_parser.c\` converts a binary ACPI resource template (for example, the Buffer returned by a device's \`_CRS\`) into bounded C structures.

It currently recognizes:

- Large I2C SerialBus descriptors (\`0x8e\`, SerialBusType 1). It extracts the bus speed, slave address, 7-bit/10-bit mode, resource-source index and optional source string.
- Large Extended Interrupt descriptors (\`0x89\`). It extracts every interrupt number plus the edge/level, active polarity, sharing and wake-capable flags.
- All other well-formed small and large descriptors are skipped using their encoded lengths. The resource template must end with EndTag (\`0x79\`).

The parser does not evaluate AML, resolve ACPI namespace paths, translate a GSI/IRQ into an XNU interrupt source, touch hardware, or execute any method. It is intentionally a bounded byte parser with fixed output limits and no dynamic allocation.

## HP Pavilion fixture

The test fixture mirrors the active resources observed for \`\\_SB.PCI0.I2C0.TPAD\`:

- I2C address \`0x15\` (7-bit)
- Bus speed 400,000 Hz
- Extended Interrupt value 74 (\`0x4a\`)
- Level-triggered, active-high, exclusive and wake-capable flags

Linux independently reported IRQ 74 in the I/O-APIC domain for \`ELAN0710:01\`. That is correlation evidence for this machine only; the parser preserves the ACPI interrupt number and does not assume all platforms map that value identically.

Run \`make test-acpi-resources\` for the portable host-side tests.
