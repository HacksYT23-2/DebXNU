#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stddef.h>
#include <string.h>

#include "../drivers/hid/i2c_hid/i2c_hid_descriptor.h"

static const uint8_t valid_descriptor[DEBXNU_I2C_HID_DESCRIPTOR_SIZE] = {
    0x1e, 0x00,             /* descriptor length: 30 */
    0x00, 0x01,             /* protocol version: 1.00 */
    0x40, 0x01,             /* report descriptor length: 320 */
    0x20, 0x00,             /* report descriptor register */
    0x30, 0x00,             /* input register */
    0x40, 0x00,             /* maximum input length: 64 */
    0x31, 0x00,             /* output register */
    0x08, 0x00,             /* maximum output length: 8 */
    0x32, 0x00,             /* command register */
    0x33, 0x00,             /* data register */
    0xf3, 0x04,             /* vendor ID: 04f3 */
    0xed, 0x30,             /* product ID: 30ed */
    0x01, 0x00,             /* version ID */
    0x00, 0x00, 0x00, 0x00  /* reserved */
};

static void test_decodes_valid_elan_descriptor(void)
{
    struct debxnu_i2c_hid_descriptor descriptor;

    assert(debxnu_i2c_hid_parse_descriptor(
        valid_descriptor, sizeof(valid_descriptor), &descriptor)
        == DEBXNU_I2C_HID_OK);

    assert(descriptor.descriptor_length == 30u);
    assert(descriptor.protocol_version == 0x0100u);
    assert(descriptor.report_descriptor_length == 320u);
    assert(descriptor.report_descriptor_register == 0x20u);
    assert(descriptor.input_register == 0x30u);
    assert(descriptor.maximum_input_length == 64u);
    assert(descriptor.output_register == 0x31u);
    assert(descriptor.maximum_output_length == 8u);
    assert(descriptor.command_register == 0x32u);
    assert(descriptor.data_register == 0x33u);
    assert(descriptor.vendor_id == 0x04f3u);
    assert(descriptor.product_id == 0x30edu);
    assert(descriptor.version_id == 1u);
}

static void test_accepts_optional_output_reports_absent(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[12] = 0u;
    bytes[13] = 0u;
    bytes[14] = 0u;
    bytes[15] = 0u;

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor) == DEBXNU_I2C_HID_OK);
    assert(descriptor.output_register == 0u);
    assert(descriptor.maximum_output_length == 0u);
}

static void test_rejects_non_30_byte_input(void)
{
    struct debxnu_i2c_hid_descriptor descriptor;
    uint8_t short_buffer[29] = {0};

    assert(debxnu_i2c_hid_parse_descriptor(
        short_buffer, sizeof(short_buffer), &descriptor)
        == DEBXNU_I2C_HID_BAD_DESCRIPTOR_SIZE);
}

static void test_rejects_wrong_protocol_version(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[2] = 0x01u;

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor)
        == DEBXNU_I2C_HID_BAD_PROTOCOL_VERSION);
}

static void test_rejects_missing_report_descriptor_register(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[6] = 0u;
    bytes[7] = 0u;

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor)
        == DEBXNU_I2C_HID_BAD_REPORT_DESCRIPTOR);
}

static void test_rejects_oversized_report_descriptor(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[4] = 0x01u;
    bytes[5] = 0x10u; /* 0x1001 bytes, above the bounded parser limit */

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor)
        == DEBXNU_I2C_HID_TRANSFER_TOO_LARGE);
}

static void test_rejects_invalid_input_length(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[10] = 0x01u;
    bytes[11] = 0u;

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor)
        == DEBXNU_I2C_HID_BAD_INPUT_REGISTER);
}

static void test_rejects_mismatched_output_register_and_length(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[14] = 0u;
    bytes[15] = 0u;

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor)
        == DEBXNU_I2C_HID_BAD_OUTPUT_REGISTERS);
}

static void test_rejects_missing_command_register(void)
{
    uint8_t bytes[sizeof(valid_descriptor)];
    struct debxnu_i2c_hid_descriptor descriptor;

    memcpy(bytes, valid_descriptor, sizeof(bytes));
    bytes[16] = 0u;
    bytes[17] = 0u;

    assert(debxnu_i2c_hid_parse_descriptor(
        bytes, sizeof(bytes), &descriptor)
        == DEBXNU_I2C_HID_BAD_COMMAND_REGISTERS);
}

static void test_rejects_null_arguments(void)
{
    struct debxnu_i2c_hid_descriptor descriptor;

    assert(debxnu_i2c_hid_parse_descriptor(
        NULL, sizeof(valid_descriptor), &descriptor)
        == DEBXNU_I2C_HID_INVALID_ARGUMENT);
    assert(debxnu_i2c_hid_parse_descriptor(
        valid_descriptor, sizeof(valid_descriptor), NULL)
        == DEBXNU_I2C_HID_INVALID_ARGUMENT);
}

int main(void)
{
    test_decodes_valid_elan_descriptor();
    test_accepts_optional_output_reports_absent();
    test_rejects_non_30_byte_input();
    test_rejects_wrong_protocol_version();
    test_rejects_missing_report_descriptor_register();
    test_rejects_oversized_report_descriptor();
    test_rejects_invalid_input_length();
    test_rejects_mismatched_output_register_and_length();
    test_rejects_missing_command_register();
    test_rejects_null_arguments();

    puts("HID-over-I2C descriptor tests: PASS (10 tests)");
    return 0;
}
