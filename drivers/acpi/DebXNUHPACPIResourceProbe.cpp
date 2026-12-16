#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/acpi/IOACPIPlatformDevice.h>
#include <libkern/c++/OSData.h>

#include "acpi_resource_parser.h"

class DebXNUHPACPIResourceProbe : public IOService {
    OSDeclareDefaultStructors(DebXNUHPACPIResourceProbe);

public:
    bool start(IOService *provider) override;
};

#define super IOService
OSDefineMetaClassAndStructors(DebXNUHPACPIResourceProbe, IOService);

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
