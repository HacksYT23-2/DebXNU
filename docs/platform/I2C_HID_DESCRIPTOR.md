# DebXNU HID-over-I2C descriptor decoder

The parser in \`drivers/hid/i2c_hid/i2c_hid_descriptor.c\` decodes the fixed 30-byte HID-over-I2C device descriptor. It preserves the report, input, output, command and data register addresses; maximum packet lengths; vendor/product/version IDs; protocol version; and reserved field.

The byte layout follows the HID-over-I2C device descriptor published in Linux's \`include/linux/hid-over-i2c.h\`, used here as a protocol reference only. No Linux driver code is copied into DebXNU.

## Validation policy

- Require exactly 30 input bytes and \`wHIDDescLength == 30\`.
- Require protocol version \`0x0100\`, matching the current Linux I2C-HID core's descriptor check.
- Require a nonempty report descriptor length and a nonzero report descriptor register.
- Bound the report descriptor to 4096 bytes.
- Require a nonzero input register and a maximum input length of at least the two-byte length prefix.
- Require nonzero command and data registers.
- Allow output reports to be absent when both output register and maximum output length are zero; reject inconsistent pairs.
- Bound input/output transfers to 4096 bytes.

The parser is generic; the fixture uses the observed ELAN vendor/product values \`04F3:30ED\` but that fixture is synthetic. No actual HID descriptor has yet been read from the laptop.

The parser performs no I2C transfers, AML evaluation, allocation, or hardware access. It is a pure byte decoder. Run \`make test-i2c-hid-descriptor\` for its host-side regression tests.
