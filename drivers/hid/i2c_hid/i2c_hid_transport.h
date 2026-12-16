#ifndef DEBXNU_I2C_HID_TRANSPORT_H
#define DEBXNU_I2C_HID_TRANSPORT_H

#include <stddef.h>
#include <stdint.h>

#include "i2c_hid_descriptor.h"

#ifdef __cplusplus
extern "C" {
#endif

enum debxnu_i2c_hid_opcode {
    DEBXNU_I2C_HID_OP_RESET = 0x01,
    DEBXNU_I2C_HID_OP_GET_REPORT = 0x02,
    DEBXNU_I2C_HID_OP_SET_REPORT = 0x03,
    DEBXNU_I2C_HID_OP_GET_IDLE = 0x04,
    DEBXNU_I2C_HID_OP_SET_IDLE = 0x05,
    DEBXNU_I2C_HID_OP_GET_PROTOCOL = 0x06,
    DEBXNU_I2C_HID_OP_SET_PROTOCOL = 0x07,
    DEBXNU_I2C_HID_OP_SET_POWER = 0x08
};

enum debxnu_i2c_hid_report_type {
    DEBXNU_I2C_HID_REPORT_INPUT = 1,
    DEBXNU_I2C_HID_REPORT_OUTPUT = 2,
    DEBXNU_I2C_HID_REPORT_FEATURE = 3
};

enum debxnu_i2c_hid_power_state {
    DEBXNU_I2C_HID_POWER_ON = 0,
    DEBXNU_I2C_HID_POWER_SLEEP = 1
};

enum debxnu_i2c_hid_transport_status {
    DEBXNU_I2C_HID_TRANSPORT_OK = 0,
    DEBXNU_I2C_HID_TRANSPORT_INVALID_ARGUMENT = -1,
    DEBXNU_I2C_HID_TRANSPORT_INVALID_COMMAND = -2,
    DEBXNU_I2C_HID_TRANSPORT_BUFFER_TOO_SMALL = -3,
    DEBXNU_I2C_HID_TRANSPORT_TRUNCATED_PACKET = -4,
    DEBXNU_I2C_HID_TRANSPORT_MALFORMED_PACKET = -5,
    DEBXNU_I2C_HID_TRANSPORT_WRONG_REPORT_ID = -6,
    DEBXNU_I2C_HID_TRANSPORT_REPORT_TOO_LARGE = -7
};

/*
 * Encode wCommandRegister + the HID-over-I2C command bytes.
 * Report IDs >= 0x0f use the protocol's sentinel nibble plus a third byte.
 */
int debxnu_i2c_hid_encode_command(
    uint8_t *buffer,
    size_t capacity,
    uint16_t command_register,
    uint8_t opcode,
    uint8_t report_type,
    uint8_t report_id,
    size_t *written);

/* Build GET_REPORT command bytes, including the trailing wDataRegister. */
int debxnu_i2c_hid_build_get_report(
    const struct debxnu_i2c_hid_descriptor *descriptor,
    uint8_t report_type,
    uint8_t report_id,
    uint8_t *buffer,
    size_t capacity,
    size_t *written);

/* Build SET_POWER (ON or SLEEP) command bytes. No I2C transfer is performed. */
int debxnu_i2c_hid_build_set_power(
    const struct debxnu_i2c_hid_descriptor *descriptor,
    enum debxnu_i2c_hid_power_state power_state,
    uint8_t *buffer,
    size_t capacity,
    size_t *written);

/*
 * Validate and strip the two-byte little-endian HID-over-I2C report length.
 * If expected_report_id is nonzero, the first report byte must match it.
 */
int debxnu_i2c_hid_parse_report_packet(
    const uint8_t *packet,
    size_t packet_length,
    uint8_t expected_report_id,
    uint8_t *report,
    size_t report_capacity,
    size_t *report_length);

#ifdef __cplusplus
}
#endif

#endif
