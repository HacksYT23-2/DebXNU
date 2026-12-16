# DebXNU HID-over-I2C command framing

The portable helper in \`drivers/hid/i2c_hid/i2c_hid_transport.c\` builds protocol command bytes and validates report packets. It is an encoding/decoding layer only; it does not call I2C APIs, issue register reads/writes, or manage interrupts.

## Implemented framing

- Encodes the two-byte little-endian command register address followed by the HID-over-I2C command byte pair.
- Uses the report-ID nibble for IDs 0–14. IDs 15–255 use the reserved 0x0f nibble and a third report-ID byte, matching the upstream Linux HID-over-I2C command encoder.
- Builds GET_REPORT requests with the descriptor's command register, opcode/type/report ID and trailing data-register address.
- Builds SET_POWER ON/SLEEP commands.
- Validates the two-byte little-endian report packet length, optional expected report ID, and caller buffer capacity before copying report bytes.

The helper is driven by parsed descriptor values and never assumes a fixed command/data register address. Its tests use a synthetic descriptor matching the known ELAN vendor/product identity, not an actual capture from the laptop.

Run \`make test-i2c-hid-transport\` for ten host-side tests.
