#include "i2c_hid_descriptor.h"

#include <string.h>

static uint16_t
read_le16(const uint8_t *p)
{
    return (uint16_t)((uint16_t)p[0] | ((uint16_t)p[1] << 8));
}

static uint32_t
read_le32(const uint8_t *p)
{
    return (uint32_t)p[0] |
        ((uint32_t)p[1] << 8) |
        ((uint32_t)p[2] << 16) |
        ((uint32_t)p[3] << 24);
}

int
debxnu_i2c_hid_parse_descriptor(
    const uint8_t *bytes,
    size_t length,
    struct debxnu_i2c_hid_descriptor *descriptor)
{
    struct debxnu_i2c_hid_descriptor parsed;

    if (bytes == NULL || descriptor == NULL)
        return DEBXNU_I2C_HID_INVALID_ARGUMENT;

    memset(descriptor, 0, sizeof(*descriptor));

    if (length != DEBXNU_I2C_HID_DESCRIPTOR_SIZE)
        return DEBXNU_I2C_HID_BAD_DESCRIPTOR_SIZE;

    parsed.descriptor_length = read_le16(bytes + 0);
    parsed.protocol_version = read_le16(bytes + 2);
    parsed.report_descriptor_length = read_le16(bytes + 4);
    parsed.report_descriptor_register = read_le16(bytes + 6);
    parsed.input_register = read_le16(bytes + 8);
    parsed.maximum_input_length = read_le16(bytes + 10);
    parsed.output_register = read_le16(bytes + 12);
    parsed.maximum_output_length = read_le16(bytes + 14);
    parsed.command_register = read_le16(bytes + 16);
    parsed.data_register = read_le16(bytes + 18);
    parsed.vendor_id = read_le16(bytes + 20);
    parsed.product_id = read_le16(bytes + 22);
    parsed.version_id = read_le16(bytes + 24);
    parsed.reserved = read_le32(bytes + 26);

    if (parsed.descriptor_length != DEBXNU_I2C_HID_DESCRIPTOR_SIZE)
        return DEBXNU_I2C_HID_BAD_DESCRIPTOR_SIZE;

    if (parsed.protocol_version != DEBXNU_I2C_HID_PROTOCOL_VERSION)
        return DEBXNU_I2C_HID_BAD_PROTOCOL_VERSION;

    if (parsed.report_descriptor_length == 0u ||
        parsed.report_descriptor_register == 0u)
        return DEBXNU_I2C_HID_BAD_REPORT_DESCRIPTOR;

    if (parsed.report_descriptor_length >
        DEBXNU_I2C_HID_MAX_REPORT_DESCRIPTOR_SIZE)
        return DEBXNU_I2C_HID_TRANSFER_TOO_LARGE;

    if (parsed.input_register == 0u || parsed.maximum_input_length < 2u)
        return DEBXNU_I2C_HID_BAD_INPUT_REGISTER;

    if (parsed.maximum_input_length > DEBXNU_I2C_HID_MAX_TRANSFER_SIZE)
        return DEBXNU_I2C_HID_TRANSFER_TOO_LARGE;

    if (parsed.command_register == 0u || parsed.data_register == 0u)
        return DEBXNU_I2C_HID_BAD_COMMAND_REGISTERS;

    /* Output reports are optional, but their register and length must agree. */
    if ((parsed.output_register == 0u) !=
        (parsed.maximum_output_length == 0u))
        return DEBXNU_I2C_HID_BAD_OUTPUT_REGISTERS;

    if (parsed.maximum_output_length > DEBXNU_I2C_HID_MAX_TRANSFER_SIZE)
        return DEBXNU_I2C_HID_TRANSFER_TOO_LARGE;

    *descriptor = parsed;
    return DEBXNU_I2C_HID_OK;
}
