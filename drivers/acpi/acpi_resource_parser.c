#include "acpi_resource_parser.h"

#include <string.h>

#define ACPI_LARGE_ITEM 0x80u
#define ACPI_LARGE_I2C_SERIALBUS 0x8eu
#define ACPI_LARGE_EXTENDED_INTERRUPT 0x89u
#define ACPI_SMALL_END_TAG 0x79u
#define ACPI_I2C_SERIALBUS_TYPE 0x01u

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

/*
 * Copy the optional ResourceSource string. The source offset is relative to
 * the beginning of the descriptor. An absent source string is represented by
 * an empty destination string.
 */
static int
copy_resource_source(
    const uint8_t *descriptor,
    size_t descriptor_length,
    size_t source_offset,
    char destination[DEBXNU_ACPI_RESOURCE_SOURCE_MAX])
{
    size_t remaining;
    size_t i;

    destination[0] = '\0';
    if (source_offset == descriptor_length)
        return DEBXNU_ACPI_RESOURCE_OK;
    if (source_offset > descriptor_length)
        return DEBXNU_ACPI_RESOURCE_MALFORMED;

    remaining = descriptor_length - source_offset;
    for (i = 0; i < remaining; ++i) {
        if (descriptor[source_offset + i] == '\0') {
            if (i >= DEBXNU_ACPI_RESOURCE_SOURCE_MAX)
                return DEBXNU_ACPI_RESOURCE_SOURCE_TOO_LONG;
            memcpy(destination, descriptor + source_offset, i);
            destination[i] = '\0';
            return DEBXNU_ACPI_RESOURCE_OK;
        }
    }

    return DEBXNU_ACPI_RESOURCE_MALFORMED;
}

static int
parse_i2c_serialbus(
    const uint8_t *descriptor,
    size_t descriptor_length,
    struct debxnu_acpi_resource_set *result)
{
    struct debxnu_acpi_i2c_resource parsed;
    uint16_t descriptor_payload_length;
    uint16_t type_data_length;
    size_t source_offset;
    int status;

    if (descriptor_length < 18u)
        return DEBXNU_ACPI_RESOURCE_TRUNCATED;

    descriptor_payload_length = read_le16(descriptor + 1);
    if ((size_t)descriptor_payload_length + 3u != descriptor_length)
        return DEBXNU_ACPI_RESOURCE_MALFORMED;

    /* Revision, source index, bus type, general flags and type flags. */
    if (descriptor[3] == 0u)
        return DEBXNU_ACPI_RESOURCE_UNSUPPORTED;
    if (descriptor[5] != ACPI_I2C_SERIALBUS_TYPE)
        return DEBXNU_ACPI_RESOURCE_UNSUPPORTED;

    type_data_length = read_le16(descriptor + 10);
    if (type_data_length < 6u)
        return DEBXNU_ACPI_RESOURCE_MALFORMED;

    source_offset = 12u + (size_t)type_data_length;
    if (source_offset > descriptor_length)
        return DEBXNU_ACPI_RESOURCE_TRUNCATED;

    memset(&parsed, 0, sizeof(parsed));
    parsed.revision_id = descriptor[3];
    parsed.resource_source_index = descriptor[4];
    parsed.general_flags = descriptor[6];
    parsed.type_specific_flags = read_le16(descriptor + 7);
    parsed.ten_bit_address = (parsed.type_specific_flags & 0x0001u) != 0u;
    parsed.bus_speed_hz = read_le32(descriptor + 12);
    parsed.slave_address = read_le16(descriptor + 16);

    if (parsed.bus_speed_hz == 0u)
        return DEBXNU_ACPI_RESOURCE_MALFORMED;
    if (parsed.ten_bit_address) {
        if (parsed.slave_address > 0x03ffu)
            return DEBXNU_ACPI_RESOURCE_MALFORMED;
    } else if (parsed.slave_address > 0x007fu) {
        return DEBXNU_ACPI_RESOURCE_MALFORMED;
    }

    status = copy_resource_source(
        descriptor, descriptor_length, source_offset, parsed.resource_source);
    if (status != DEBXNU_ACPI_RESOURCE_OK)
        return status;

    if (result->i2c_count >= DEBXNU_ACPI_MAX_I2C_RESOURCES)
        return DEBXNU_ACPI_RESOURCE_TOO_MANY;

    result->i2c[result->i2c_count++] = parsed;
    return DEBXNU_ACPI_RESOURCE_OK;
}

static int
parse_extended_interrupt(
    const uint8_t *descriptor,
    size_t descriptor_length,
    struct debxnu_acpi_resource_set *result)
{
    struct debxnu_acpi_interrupt_resource parsed;
    uint16_t descriptor_payload_length;
    uint8_t count;
    size_t source_offset;
    size_t required_length;
    size_t i;
    int status;

    if (descriptor_length < 10u)
        return DEBXNU_ACPI_RESOURCE_TRUNCATED;

    descriptor_payload_length = read_le16(descriptor + 1);
    if ((size_t)descriptor_payload_length + 3u != descriptor_length)
        return DEBXNU_ACPI_RESOURCE_MALFORMED;

    count = descriptor[4];
    if (count == 0u || count > DEBXNU_ACPI_MAX_IRQS_PER_RESOURCE)
        return DEBXNU_ACPI_RESOURCE_TOO_MANY;

    /* Flags + count + N DWORD interrupt numbers + source index. */
    required_length = 3u + 2u + ((size_t)count * 4u) + 1u;
    if (descriptor_length < required_length)
        return DEBXNU_ACPI_RESOURCE_TRUNCATED;

    source_offset = 5u + ((size_t)count * 4u) + 1u;
    memset(&parsed, 0, sizeof(parsed));
    parsed.flags = descriptor[3];
    parsed.interrupt_count = count;
    parsed.resource_source_index = descriptor[5u + ((size_t)count * 4u)];

    /* ACPI Extended IRQ flag bits: edge, active-low, shared and wake. */
    parsed.edge_triggered = (parsed.flags & 0x02u) != 0u;
    parsed.active_low = (parsed.flags & 0x04u) != 0u;
    parsed.shared = (parsed.flags & 0x08u) != 0u;
    parsed.wake_capable = (parsed.flags & 0x10u) != 0u;

    for (i = 0; i < count; ++i)
        parsed.interrupts[i] = read_le32(descriptor + 5u + (i * 4u));

    status = copy_resource_source(
        descriptor, descriptor_length, source_offset, parsed.resource_source);
    if (status != DEBXNU_ACPI_RESOURCE_OK)
        return status;

    if (result->interrupt_count >= DEBXNU_ACPI_MAX_INTERRUPT_RESOURCES)
        return DEBXNU_ACPI_RESOURCE_TOO_MANY;

    result->interrupt[result->interrupt_count++] = parsed;
    return DEBXNU_ACPI_RESOURCE_OK;
}

int
debxnu_acpi_parse_resource_template(
    const uint8_t *bytes,
    size_t length,
    struct debxnu_acpi_resource_set *result)
{
    size_t offset = 0u;
    bool found_end_tag = false;
    int status = DEBXNU_ACPI_RESOURCE_OK;

    if (bytes == NULL || result == NULL || length == 0u)
        return DEBXNU_ACPI_RESOURCE_INVALID_ARGUMENT;

    memset(result, 0, sizeof(*result));

    while (offset < length) {
        uint8_t tag = bytes[offset];
        size_t item_length;

        if (tag == ACPI_SMALL_END_TAG) {
            if (offset + 2u > length) {
                status = DEBXNU_ACPI_RESOURCE_TRUNCATED;
                goto fail;
            }
            found_end_tag = true;
            offset += 2u;
            break;
        }

        if ((tag & ACPI_LARGE_ITEM) != 0u) {
            uint16_t payload_length;

            if (length - offset < 3u) {
                status = DEBXNU_ACPI_RESOURCE_TRUNCATED;
                goto fail;
            }
            payload_length = read_le16(bytes + offset + 1u);
            item_length = 3u + (size_t)payload_length;
            if (item_length > length - offset) {
                status = DEBXNU_ACPI_RESOURCE_TRUNCATED;
                goto fail;
            }

            if (tag == ACPI_LARGE_I2C_SERIALBUS) {
                /*
                 * ACPI reuses 0x8e for I2C, SPI and UART. Only parse the
                 * I2C SerialBusType (1); skip other well-formed bus types.
                 */
                if (item_length < 6u) {
                    status = DEBXNU_ACPI_RESOURCE_TRUNCATED;
                } else if (bytes[offset + 5u] == ACPI_I2C_SERIALBUS_TYPE) {
                    status = parse_i2c_serialbus(
                        bytes + offset, item_length, result);
                }
            } else if (tag == ACPI_LARGE_EXTENDED_INTERRUPT) {
                status = parse_extended_interrupt(
                    bytes + offset, item_length, result);
            }
            if (status != DEBXNU_ACPI_RESOURCE_OK)
                goto fail;
        } else {
            size_t payload_length = (size_t)(tag & 0x07u);

            item_length = 1u + payload_length;
            if (item_length > length - offset) {
                status = DEBXNU_ACPI_RESOURCE_TRUNCATED;
                goto fail;
            }
        }

        offset += item_length;
    }

    if (!found_end_tag) {
        status = DEBXNU_ACPI_RESOURCE_MISSING_END_TAG;
        goto fail;
    }

    /* Only checksum/padding bytes may follow the EndTag. */
    while (offset < length) {
        if (bytes[offset++] != 0u) {
            status = DEBXNU_ACPI_RESOURCE_MALFORMED;
            goto fail;
        }
    }

    return DEBXNU_ACPI_RESOURCE_OK;

fail:
    memset(result, 0, sizeof(*result));
    return status;
}
