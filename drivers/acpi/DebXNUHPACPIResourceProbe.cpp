#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>
#include <libkern/c++/OSData.h>
#include <libkern/c++/OSArray.h>
#include <libkern/c++/OSNumber.h>

#include "acpi_resource_parser.h"

class DebXNUHPACPIResourceProbe : public IOService {
    OSDeclareDefaultStructors(DebXNUHPACPIResourceProbe);

public:
    bool start(IOService *provider) override;
};

#define super IOService
OSDefineMetaClassAndStructors(DebXNUHPACPIResourceProbe, IOService);

static bool
queryHIDI2CDescriptorRegister(
    IOACPIPlatformDevice *acpi_device,
    UInt16 *descriptor_register)
{
    /*
     * ACPI ToUUID byte order for 3cdff6f7-4267-4555-ad05-b30a3d8938de:
     * the first 32/16/16-bit fields are little-endian in the UUID buffer.
     */
    static const UInt8 hid_i2c_uuid[16] = {
        0xf7, 0xf6, 0xdf, 0x3c, 0x67, 0x42, 0x55, 0x45,
        0xad, 0x05, 0xb3, 0x0a, 0x3d, 0x89, 0x38, 0xde
    };
    OSData *uuid = NULL;
    OSNumber *revision = NULL;
    OSNumber *function = NULL;
    OSArray *function_arguments = NULL;
    OSObject *result = NULL;
    OSObject *parameters[4];
    IOReturn status;
    bool supported = false;

    if (acpi_device == NULL || descriptor_register == NULL)
        return false;

    *descriptor_register = 0;

    uuid = OSData::withBytes(hid_i2c_uuid, sizeof(hid_i2c_uuid));
    revision = OSNumber::withNumber(1ULL, 32);
    function = OSNumber::withNumber(0ULL, 32);
    function_arguments = OSArray::withCapacity(1);
    if (uuid == NULL || revision == NULL || function == NULL ||
        function_arguments == NULL)
        goto cleanup;

    parameters[0] = uuid;
    parameters[1] = revision;
    parameters[2] = function;
    parameters[3] = function_arguments;

    /* Query supported functions. The DSDT returns a one-byte bitmap 0x03. */
    status = acpi_device->evaluateObject("_DSM", &result, parameters, 4);
    if (status != kIOReturnSuccess || result == NULL)
        goto cleanup;

    {
        OSData *support = OSDynamicCast(OSData, result);
        const UInt8 *support_bytes;
        if (support == NULL || support->getLength() < 1)
            goto cleanup;
        support_bytes = static_cast<const UInt8 *>(support->getBytesNoCopy());
        if ((support_bytes[0] & 0x02u) == 0u)
            goto cleanup;
        supported = true;
    }
    result->release();
    result = NULL;

    function->setValue(1ULL);
    status = acpi_device->evaluateObject("_DSM", &result, parameters, 4);
    if (status != kIOReturnSuccess || result == NULL)
        goto cleanup;

    {
        OSNumber *address = OSDynamicCast(OSNumber, result);
        UInt32 value;
        if (address == NULL)
            goto cleanup;
        value = address->unsigned32BitValue();
        if (value == 0u || value > 0xffffu)
            goto cleanup;
        *descriptor_register = static_cast<UInt16>(value);
    }

cleanup:
    if (result != NULL)
        result->release();
    if (function_arguments != NULL)
        function_arguments->release();
    if (function != NULL)
        function->release();
    if (revision != NULL)
        revision->release();
    if (uuid != NULL)
        uuid->release();

    return supported && (*descriptor_register != 0u);
}

bool
DebXNUHPACPIResourceProbe::start(IOService *provider)
{
    IOACPIPlatformDevice *acpi_device;
    OSObject *resource_object = NULL;
    OSData *resource_data;
    const UInt8 *bytes;
    size_t length;
    struct debxnu_acpi_resource_set resources;
    IOReturn status;
    UInt16 hid_descriptor_register = 0;
    int parse_status;
    size_t i;
    size_t j;

    if (!super::start(provider))
        return false;

    acpi_device = OSDynamicCast(IOACPIPlatformDevice, provider);
    if (acpi_device == NULL) {
        IOLog("DebXNUHPACPIResourceProbe: provider is not IOACPIPlatformDevice\n");
        return false;
    }

    /*
     * Evaluate only the ACPI _CRS resource method. This does not issue an
     * I2C transaction or program the LPSS controller; AML execution is still
     * firmware code, so this service is opt-in and excluded from the default
     * boot collection.
     */
    status = acpi_device->evaluateObject("_CRS", &resource_object);
    if (status != kIOReturnSuccess || resource_object == NULL) {
        IOLog("DebXNUHPACPIResourceProbe: _CRS evaluation failed: 0x%x\n", status);
        if (resource_object != NULL)
            resource_object->release();
        return false;
    }

    resource_data = OSDynamicCast(OSData, resource_object);
    if (resource_data == NULL) {
        IOLog("DebXNUHPACPIResourceProbe: _CRS did not return OSData\n");
        resource_object->release();
        return false;
    }

    bytes = static_cast<const UInt8 *>(resource_data->getBytesNoCopy());
    length = static_cast<size_t>(resource_data->getLength());
    parse_status = debxnu_acpi_parse_resource_template(bytes, length, &resources);
    resource_object->release();

    if (parse_status != DEBXNU_ACPI_RESOURCE_OK) {
        IOLog("DebXNUHPACPIResourceProbe: _CRS parser rejected template: %d\n",
            parse_status);
        return false;
    }

    if (queryHIDI2CDescriptorRegister(acpi_device, &hid_descriptor_register)) {
        IOLog("DebXNUHPACPIResourceProbe: HID-I2C _DSM descriptor register=0x%04x\\n",
            hid_descriptor_register);
    } else {
        IOLog("DebXNUHPACPIResourceProbe: HID-I2C _DSM did not provide a usable descriptor register\\n");
    }

    IOLog("DebXNUHPACPIResourceProbe: parsed _CRS: %u I2C resource(s), "
          "%u interrupt resource(s)\n",
          static_cast<unsigned int>(resources.i2c_count),
          static_cast<unsigned int>(resources.interrupt_count));

    for (i = 0; i < resources.i2c_count; ++i) {
        const struct debxnu_acpi_i2c_resource *i2c = &resources.i2c[i];
        IOLog("DebXNUHPACPIResourceProbe: I2C address=0x%x speed=%u Hz "
              "10-bit=%u source-index=%u source='%s'\n",
              i2c->slave_address,
              i2c->bus_speed_hz,
              i2c->ten_bit_address ? 1u : 0u,
              i2c->resource_source_index,
              i2c->resource_source);
    }

    for (i = 0; i < resources.interrupt_count; ++i) {
        const struct debxnu_acpi_interrupt_resource *irq = &resources.interrupt[i];
        for (j = 0; j < irq->interrupt_count; ++j) {
            IOLog("DebXNUHPACPIResourceProbe: IRQ=%u edge=%u active-low=%u "
                  "shared=%u wake=%u source-index=%u source='%s'\n",
                  irq->interrupts[j],
                  irq->edge_triggered ? 1u : 0u,
                  irq->active_low ? 1u : 0u,
                  irq->shared ? 1u : 0u,
                  irq->wake_capable ? 1u : 0u,
                  irq->resource_source_index,
                  irq->resource_source);
        }
    }

    registerService();
    return true;
}
