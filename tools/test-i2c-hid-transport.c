#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "../drivers/hid/i2c_hid/i2c_hid_descriptor.h"
#include "../drivers/hid/i2c_hid/i2c_hid_transport.h"

static const struct debxnu_i2c_hid_descriptor descriptor = {
    30u, 0x0100u, 320u, 0x20u, 0x30u, 64u, 0x31u, 8u,
    0x32u, 0x33u, 0x04f3u, 0x30edu, 1u, 0u
};

static void test_short_report_id_encoding(void)
{
    uint8_t buffer[8] = {0};
    size_t written = 0;

    assert(debxnu_i2c_hid_encode_command(
        buffer, sizeof(buffer), 0x1234u,
        DEBXNU_I2C_HID_OP_GET_REPORT,
        DEBXNU_I2C_HID_REPORT_INPUT, 7u, &written)
        == DEBXNU_I2C_HID_TRANSPORT_OK);
    assert(written == 4u);
    assert(buffer[0] == 0x34u && buffer[1] == 0x12u);
    assert(buffer[2] == 0x17u && buffer[3] == 0x02u);
}

static void test_extended_report_id_encoding(void)
{
    uint8_t buffer[8] = {0};
    size_t written = 0;

    assert(debxnu_i2c_hid_encode_command(
        buffer, sizeof(buffer), 0x0032u,
        DEBXNU_I2C_HID_OP_GET_REPORT,
        DEBXNU_I2C_HID_REPORT_FEATURE, 0x2au, &written)
        == DEBXNU_I2C_HID_TRANSPORT_OK);
    assert(written == 5u);
    assert(buffer[0] == 0x32u && buffer[1] == 0x00u);
    assert(buffer[2] == 0x3fu && buffer[3] == 0x02u);
    assert(buffer[4] == 0x2au);
}

static void test_build_get_report_includes_data_register(void)
{
    uint8_t buffer[8] = {0};
    size_t written = 0;

    assert(debxnu_i2c_hid_build_get_report(
        &descriptor, DEBXNU_I2C_HID_REPORT_INPUT, 1u,
        buffer, sizeof(buffer), &written) == DEBXNU_I2C_HID_TRANSPORT_OK);
    assert(written == 6u);
    assert(buffer[0] == 0x32u && buffer[1] == 0x00u);
    assert(buffer[2] == 0x11u && buffer[3] == 0x02u);
    assert(buffer[4] == 0x33u && buffer[5] == 0x00u);
}

static void test_build_set_power_on(void)
{
    uint8_t buffer[8] = {0};
    size_t written = 0;

    assert(debxnu_i2c_hid_build_set_power(
        &descriptor, DEBXNU_I2C_HID_POWER_ON,
        buffer, sizeof(buffer), &written) == DEBXNU_I2C_HID_TRANSPORT_OK);
    assert(written == 4u);
    assert(buffer[0] == 0x32u && buffer[1] == 0x00u);
    assert(buffer[2] == 0x00u && buffer[3] == 0x08u);
}

static void test_parse_valid_input_report(void)
{
    const uint8_t packet[] = {0x05, 0x00, 0x01, 0xaa, 0xbb};
    uint8_t report[8] = {0};
    size_t report_length = 0;

    assert(debxnu_i2c_hid_parse_report_packet(
        packet, sizeof(packet), 1u, report, sizeof(report), &report_length)
        == DEBXNU_I2C_HID_TRANSPORT_OK);
    assert(report_length == 3u);
    assert(report[0] == 1u && report[1] == 0xaau && report[2] == 0xbbu);
}

static void test_accept_empty_report_packet(void)
{
    const uint8_t packet[] = {0x02, 0x00};
    uint8_t report[2] = {0};
    size_t report_length = 99u;

    assert(debxnu_i2c_hid_parse_report_packet(
        packet, sizeof(packet), 0u, report, sizeof(report), &report_length)
        == DEBXNU_I2C_HID_TRANSPORT_OK);
    assert(report_length == 0u);
}

static void test_reject_truncated_packet(void)
{
    const uint8_t packet[] = {0x06, 0x00, 0x01, 0xaa};
    uint8_t report[8];
    size_t report_length = 0;

    assert(debxnu_i2c_hid_parse_report_packet(
        packet, sizeof(packet), 0u, report, sizeof(report), &report_length)
        == DEBXNU_I2C_HID_TRANSPORT_TRUNCATED_PACKET);
}

static void test_reject_wrong_report_id(void)
{
    const uint8_t packet[] = {0x03, 0x00, 0x02};
    uint8_t report[8];
    size_t report_length = 0;

    assert(debxnu_i2c_hid_parse_report_packet(
        packet, sizeof(packet), 1u, report, sizeof(report), &report_length)
        == DEBXNU_I2C_HID_TRANSPORT_WRONG_REPORT_ID);
}

static void test_reject_small_command_buffer(void)
{
    uint8_t buffer[3];
    size_t written = 0;

    assert(debxnu_i2c_hid_encode_command(
        buffer, sizeof(buffer), 0x32u,
        DEBXNU_I2C_HID_OP_RESET, 0u, 0u, &written)
        == DEBXNU_I2C_HID_TRANSPORT_BUFFER_TOO_SMALL);
}

static void test_reject_invalid_power_state(void)
{
    uint8_t buffer[8];
    size_t written = 0;

    assert(debxnu_i2c_hid_build_set_power(
        &descriptor, (enum debxnu_i2c_hid_power_state)3,
        buffer, sizeof(buffer), &written)
        == DEBXNU_I2C_HID_TRANSPORT_INVALID_COMMAND);
}

int main(void)
{
    test_short_report_id_encoding();
    test_extended_report_id_encoding();
    test_build_get_report_includes_data_register();
    test_build_set_power_on();
    test_parse_valid_input_report();
    test_accept_empty_report_packet();
    test_reject_truncated_packet();
    test_reject_wrong_report_id();
    test_reject_small_command_buffer();
    test_reject_invalid_power_state();

    puts("HID-over-I2C transport tests: PASS (10 tests)");
    return 0;
}
