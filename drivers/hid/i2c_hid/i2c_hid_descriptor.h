#ifndef DEBXNU_I2C_HID_DESCRIPTOR_H
#define DEBXNU_I2C_HID_DESCRIPTOR_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define DEBXNU_I2C_HID_DESCRIPTOR_SIZE 30u
#define DEBXNU_I2C_HID_MAX_REPORT_DESCRIPTOR_SIZE 4096u
#define DEBXNU_I2C_HID_MAX_TRANSFER_SIZE 4096u
#define DEBXNU_I2C_HID_PROTOCOL_VERSION 0x0100u

enum debxnu_i2c_hid_status {
    DEBXNU_I2C_HID_OK = 0,
    DEBXNU_I2C_HID_INVALID_ARGUMENT = -1,
    DEBXNU_I2C_HID_BAD_DESCRIPTOR_SIZE = -2,
    DEBXNU_I2C_HID_BAD_PROTOCOL_VERSION = -3,
    DEBXNU_I2C_HID_BAD_REPORT_DESCRIPTOR = -4,
    DEBXNU_I2C_HID_BAD_INPUT_REGISTER = -5,
    DEBXNU_I2C_HID_BAD_COMMAND_REGISTERS = -6,
    DEBXNU_I2C_HID_BAD_OUTPUT_REGISTERS = -7,
    DEBXNU_I2C_HID_TRANSFER_TOO_LARGE = -8
};

struct debxnu_i2c_hid_descriptor {
    uint16_t descriptor_length;
    uint16_t protocol_version;
    uint16_t report_descriptor_length;
    uint16_t report_descriptor_register;
    uint16_t input_register;
    uint16_t maximum_input_length;
    uint16_t output_register;
    uint16_t maximum_output_length;
    uint16_t command_register;
    uint16_t data_register;
    uint16_t vendor_id;
    uint16_t product_id;
    uint16_t version_id;
    uint32_t reserved;
};

/*
 * Parse the fixed 30-byte HID-over-I2C device descriptor.
 *
 * All multi-byte fields are little-endian on the wire. This routine performs
 * no I2C transfers, AML evaluation, allocation, or hardware access.
 * On failure, the output structure is cleared.
 */
int debxnu_i2c_hid_parse_descriptor(
    const uint8_t *bytes,
    size_t length,
    struct debxnu_i2c_hid_descriptor *descriptor);

#ifdef __cplusplus
}
#endif

#endif
