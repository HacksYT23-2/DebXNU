#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#include "../drivers/acpi/acpi_resource_parser.h"

/*
 * The fixture models the _CRS resources observed on the HP Pavilion:
 * I2C SerialBusV2, 7-bit address 0x15, 400 kHz, followed by SBFI IRQ 0x4a
 * configured level/active-high/exclusive-and-wake, then EndTag.
 */
static const uint8_t hp_tpad_resources[] = {
    0x8e, 0x10, 0x00,             /* Large I2C SerialBus descriptor, len 16 */
    0x01,                         /* Revision ID */
    0x00,                         /* Resource source index */
    0x01,                         /* I2C bus type */
    0x00,                         /* General flags */
    0x00, 0x00,                   /* Type-specific flags */
    0x01,                         /* Type-specific revision */
    0x06, 0x00,                   /* Type-specific data length */
    0x80, 0x1a, 0x06, 0x00,       /* 400000 Hz */
    0x15, 0x00,                   /* 7-bit slave address 0x15 */
    0x00,                         /* Empty ResourceSource string */
    0x89, 0x08, 0x00,             /* Extended IRQ descriptor, len 8 */
    0x10,                         /* Consumer, level, high, exclusive, wake */
    0x01,                         /* One interrupt */
    0x4a, 0x00, 0x00, 0x00,       /* IRQ 74 */
    0x00,                         /* Resource source index */
    0x00,                         /* Empty ResourceSource string */
    0x79, 0x00                    /* EndTag and checksum */
};

static void test_hp_touchpad_resources(void)
{
    struct debxnu_acpi_resource_set set;

    assert(debxnu_acpi_parse_resource_template(
        hp_tpad_resources, sizeof(hp_tpad_resources), &set)
        == DEBXNU_ACPI_RESOURCE_OK);
    assert(set.i2c_count == 1u);
    assert(set.interrupt_count == 1u);

    assert(set.i2c[0].revision_id == 1u);
    assert(set.i2c[0].slave_address == 0x15u);
    assert(set.i2c[0].bus_speed_hz == 400000u);
    assert(set.i2c[0].ten_bit_address == false);

    assert(set.interrupt[0].interrupt_count == 1u);
    assert(set.interrupt[0].interrupts[0] == 74u);
    assert(set.interrupt[0].edge_triggered == false);
    assert(set.interrupt[0].active_low == false);
    assert(set.interrupt[0].shared == false);
    assert(set.interrupt[0].wake_capable == true);
}

static void test_skips_unknown_small_descriptor(void)
{
    const uint8_t resources[] = {
        0x22, 0x34, 0x12,             /* Unknown small item with 2-byte payload */
        0x79, 0x00
    };
    struct debxnu_acpi_resource_set set;

    assert(debxnu_acpi_parse_resource_template(
        resources, sizeof(resources), &set) == DEBXNU_ACPI_RESOURCE_OK);
    assert(set.i2c_count == 0u);
    assert(set.interrupt_count == 0u);
}

static void test_skips_non_i2c_serialbus_descriptor(void)
{
    uint8_t resources[sizeof(hp_tpad_resources)];
    struct debxnu_acpi_resource_set set;

    memcpy(resources, hp_tpad_resources, sizeof(resources));
    resources[5] = 2u; /* SPI SerialBusType: valid, but not an I2C resource. */

    assert(debxnu_acpi_parse_resource_template(
        resources, sizeof(resources), &set) == DEBXNU_ACPI_RESOURCE_OK);
    assert(set.i2c_count == 0u);
    assert(set.interrupt_count == 1u);
    assert(set.interrupt[0].interrupts[0] == 74u);
}

static void test_rejects_truncated_large_descriptor(void)
{
    const uint8_t resources[] = {0x8e, 0x10, 0x00, 0x01, 0x00};
    struct debxnu_acpi_resource_set set;

    assert(debxnu_acpi_parse_resource_template(
        resources, sizeof(resources), &set) == DEBXNU_ACPI_RESOURCE_TRUNCATED);
    assert(set.i2c_count == 0u);
    assert(set.interrupt_count == 0u);
}

static void test_rejects_i2c_address_out_of_range(void)
{
    uint8_t resources[sizeof(hp_tpad_resources)];
    struct debxnu_acpi_resource_set set;

    memcpy(resources, hp_tpad_resources, sizeof(resources));
    resources[16] = 0x80; /* 7-bit address cannot exceed 0x7f */

    assert(debxnu_acpi_parse_resource_template(
        resources, sizeof(resources), &set) == DEBXNU_ACPI_RESOURCE_MALFORMED);
    assert(set.i2c_count == 0u);
}

static void test_rejects_missing_end_tag(void)
{
    struct debxnu_acpi_resource_set set;

    assert(debxnu_acpi_parse_resource_template(
        hp_tpad_resources, sizeof(hp_tpad_resources) - 2u, &set)
        == DEBXNU_ACPI_RESOURCE_MISSING_END_TAG);
    assert(set.i2c_count == 0u);
}

static void test_rejects_invalid_interrupt_count(void)
{
    uint8_t resources[sizeof(hp_tpad_resources)];
    struct debxnu_acpi_resource_set set;

    memcpy(resources, hp_tpad_resources, sizeof(resources));
    resources[23] = 0u; /* Extended IRQ count is at descriptor offset +4. */

    assert(debxnu_acpi_parse_resource_template(
        resources, sizeof(resources), &set) == DEBXNU_ACPI_RESOURCE_TOO_MANY);
    assert(set.i2c_count == 0u);
    assert(set.interrupt_count == 0u);
}

static void test_rejects_null_arguments(void)
{
    struct debxnu_acpi_resource_set set;

    assert(debxnu_acpi_parse_resource_template(
        NULL, sizeof(hp_tpad_resources), &set)
        == DEBXNU_ACPI_RESOURCE_INVALID_ARGUMENT);
    assert(debxnu_acpi_parse_resource_template(
        hp_tpad_resources, sizeof(hp_tpad_resources), NULL)
        == DEBXNU_ACPI_RESOURCE_INVALID_ARGUMENT);
}

int main(void)
{
    test_hp_touchpad_resources();
    test_skips_unknown_small_descriptor();
    test_skips_non_i2c_serialbus_descriptor();
    test_rejects_truncated_large_descriptor();
    test_rejects_i2c_address_out_of_range();
    test_rejects_missing_end_tag();
    test_rejects_invalid_interrupt_count();
    test_rejects_null_arguments();
    puts("ACPI resource parser tests: PASS (8 tests)");
    return 0;
}
