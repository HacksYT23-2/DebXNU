#include "i2c_hid_transport.h"

#include <string.h>

static void
write_le16(uint8_t *p, uint16_t value)
{
    p[0] = (uint8_t)(value & 0xffu);
    p[1] = (uint8_t)(value >> 8);
}

int
debxnu_i2c_hid_encode_command(
    uint8_t *buffer,
    size_t capacity,
    uint16_t command_register,
    uint8_t opcode,
    uint8_t report_type,
    uint8_t report_id,
    size_t *written)
{
    size_t required;
    uint8_t encoded_report_id;

    if (written != NULL)
        *written = 0u;

    if (buffer == NULL || written == NULL || command_register == 0u)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_ARGUMENT;

    if (opcode < DEBXNU_I2C_HID_OP_RESET ||
        opcode > DEBXNU_I2C_HID_OP_SET_POWER ||
        report_type > DEBXNU_I2C_HID_REPORT_FEATURE)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_COMMAND;

    required = report_id < 0x0fu ? 4u : 5u;
    if (capacity < required)
        return DEBXNU_I2C_HID_TRANSPORT_BUFFER_TOO_SMALL;

    encoded_report_id = report_id < 0x0fu ? report_id : 0x0fu;

    write_le16(buffer, command_register);
    buffer[2] = (uint8_t)((report_type << 4) | encoded_report_id);
    buffer[3] = opcode;
    if (required == 5u)
        buffer[4] = report_id;

    *written = required;
    return DEBXNU_I2C_HID_TRANSPORT_OK;
}

int
debxnu_i2c_hid_build_get_report(
    const struct debxnu_i2c_hid_descriptor *descriptor,
    uint8_t report_type,
    uint8_t report_id,
    uint8_t *buffer,
    size_t capacity,
    size_t *written)
{
    size_t length;
    int status;

    if (written != NULL)
        *written = 0u;

    if (descriptor == NULL || buffer == NULL || written == NULL)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_ARGUMENT;
    if (descriptor->command_register == 0u || descriptor->data_register == 0u)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_COMMAND;
    if (report_type != DEBXNU_I2C_HID_REPORT_INPUT &&
        report_type != DEBXNU_I2C_HID_REPORT_OUTPUT &&
        report_type != DEBXNU_I2C_HID_REPORT_FEATURE)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_COMMAND;

    status = debxnu_i2c_hid_encode_command(
        buffer, capacity, descriptor->command_register,
        DEBXNU_I2C_HID_OP_GET_REPORT, report_type, report_id, &length);
    if (status != DEBXNU_I2C_HID_TRANSPORT_OK)
        return status;
    if (capacity - length < 2u)
        return DEBXNU_I2C_HID_TRANSPORT_BUFFER_TOO_SMALL;

    write_le16(buffer + length, descriptor->data_register);
    *written = length + 2u;
    return DEBXNU_I2C_HID_TRANSPORT_OK;
}

int
debxnu_i2c_hid_build_set_power(
    const struct debxnu_i2c_hid_descriptor *descriptor,
    enum debxnu_i2c_hid_power_state power_state,
    uint8_t *buffer,
    size_t capacity,
    size_t *written)
{
    if (descriptor == NULL || written == NULL)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_ARGUMENT;
    if (power_state != DEBXNU_I2C_HID_POWER_ON &&
        power_state != DEBXNU_I2C_HID_POWER_SLEEP)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_COMMAND;

    return debxnu_i2c_hid_encode_command(
        buffer, capacity, descriptor->command_register,
        DEBXNU_I2C_HID_OP_SET_POWER, 0u, (uint8_t)power_state, written);
}

int
debxnu_i2c_hid_parse_report_packet(
    const uint8_t *packet,
    size_t packet_length,
    uint8_t expected_report_id,
    uint8_t *report,
    size_t report_capacity,
    size_t *report_length)
{
    size_t declared_length;
    size_t payload_length;
    const uint8_t *payload;

    if (report_length != NULL)
        *report_length = 0u;

    if (packet == NULL || report_length == NULL ||
        (report == NULL && report_capacity != 0u))
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_ARGUMENT;

    if (packet_length < 2u)
        return DEBXNU_I2C_HID_TRANSPORT_TRUNCATED_PACKET;

    declared_length = (size_t)packet[0] | ((size_t)packet[1] << 8);
    if (declared_length < 2u)
        return DEBXNU_I2C_HID_TRANSPORT_MALFORMED_PACKET;
    if (declared_length > packet_length)
        return DEBXNU_I2C_HID_TRANSPORT_TRUNCATED_PACKET;
    if (declared_length - 2u > DEBXNU_I2C_HID_MAX_TRANSFER_SIZE)
        return DEBXNU_I2C_HID_TRANSPORT_REPORT_TOO_LARGE;

    payload = packet + 2u;
    payload_length = declared_length - 2u;

    if (payload_length == 0u) {
        *report_length = 0u;
        return DEBXNU_I2C_HID_TRANSPORT_OK;
    }

    if (expected_report_id != 0u && payload[0] != expected_report_id)
        return DEBXNU_I2C_HID_TRANSPORT_WRONG_REPORT_ID;

    if (payload_length > report_capacity)
        return DEBXNU_I2C_HID_TRANSPORT_BUFFER_TOO_SMALL;
    if (payload_length != 0u && report == NULL)
        return DEBXNU_I2C_HID_TRANSPORT_INVALID_ARGUMENT;

    memcpy(report, payload, payload_length);
    *report_length = payload_length;
    return DEBXNU_I2C_HID_TRANSPORT_OK;
}
