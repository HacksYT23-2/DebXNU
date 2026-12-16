#ifndef DEBXNU_ACPI_RESOURCE_PARSER_H
#define DEBXNU_ACPI_RESOURCE_PARSER_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define DEBXNU_ACPI_MAX_I2C_RESOURCES 4u
#define DEBXNU_ACPI_MAX_INTERRUPT_RESOURCES 8u
#define DEBXNU_ACPI_MAX_IRQS_PER_RESOURCE 8u
#define DEBXNU_ACPI_RESOURCE_SOURCE_MAX 96u

enum debxnu_acpi_resource_status {
    DEBXNU_ACPI_RESOURCE_OK = 0,
    DEBXNU_ACPI_RESOURCE_INVALID_ARGUMENT = -1,
    DEBXNU_ACPI_RESOURCE_TRUNCATED = -2,
    DEBXNU_ACPI_RESOURCE_MALFORMED = -3,
    DEBXNU_ACPI_RESOURCE_UNSUPPORTED = -4,
    DEBXNU_ACPI_RESOURCE_TOO_MANY = -5,
    DEBXNU_ACPI_RESOURCE_SOURCE_TOO_LONG = -6,
    DEBXNU_ACPI_RESOURCE_MISSING_END_TAG = -7
};

struct debxnu_acpi_i2c_resource {
    uint8_t revision_id;
    uint8_t resource_source_index;
    uint8_t general_flags;
    uint16_t type_specific_flags;
    uint32_t bus_speed_hz;
    uint16_t slave_address;
    bool ten_bit_address;
    char resource_source[DEBXNU_ACPI_RESOURCE_SOURCE_MAX];
};

struct debxnu_acpi_interrupt_resource {
    uint8_t flags;
    uint8_t resource_source_index;
    uint8_t interrupt_count;
    uint32_t interrupts[DEBXNU_ACPI_MAX_IRQS_PER_RESOURCE];
    bool edge_triggered;
    bool active_low;
    bool shared;
    bool wake_capable;
    char resource_source[DEBXNU_ACPI_RESOURCE_SOURCE_MAX];
};

struct debxnu_acpi_resource_set {
    size_t i2c_count;
    size_t interrupt_count;
    struct debxnu_acpi_i2c_resource i2c[DEBXNU_ACPI_MAX_I2C_RESOURCES];
    struct debxnu_acpi_interrupt_resource
        interrupt[DEBXNU_ACPI_MAX_INTERRUPT_RESOURCES];
};

/*
 * Parse an ACPI resource template returned by a device's _CRS method.
 *
 * This bounded parser recognizes Large Item I2C SerialBus descriptors
 * (0x8e, SerialBusType 1) and Extended Interrupt descriptors (0x89).
 * Other well-formed descriptors are skipped. No AML is executed and no
 * hardware is accessed.
 *
 * The complete template must contain an EndTag (small item 0x79). Output is
 * cleared before parsing. On any error, output is cleared again.
 */
int debxnu_acpi_parse_resource_template(
    const uint8_t *bytes,
    size_t length,
    struct debxnu_acpi_resource_set *result);

#ifdef __cplusplus
}
#endif

#endif
