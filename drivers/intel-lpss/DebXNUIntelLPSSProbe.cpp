#include <IOKit/IOLib.h>
#include <IOKit/IOService.h>
#include <IOKit/IOMemoryDescriptor.h>
#include <IOKit/IODeviceMemory.h>
#include <IOKit/pci/IOPCIDevice.h>

#include "../i2c/designware/dw_i2c_readonly.h"

class DebXNUIntelLPSSProbe : public IOService {
    OSDeclareDefaultStructors(DebXNUIntelLPSSProbe);

public:
    bool start(IOService *provider) override;
};

#define super IOService
OSDefineMetaClassAndStructors(DebXNUIntelLPSSProbe, IOService);

bool
DebXNUIntelLPSSProbe::start(IOService *provider)
{
    IOPCIDevice *pci;
    IODeviceMemory *bar0;
    UInt16 vendor;
    UInt16 device;
    UInt32 component_type = 0;
    UInt32 component_version = 0;
    UInt32 component_parameters = 0;
    IOReturn status;
    debxnu_dw_i2c_component_snapshot snapshot;

    if (!super::start(provider))
        return false;

    pci = OSDynamicCast(IOPCIDevice, provider);
    if (pci == NULL) {
        IOLog("DebXNUIntelLPSSProbe: provider is not IOPCIDevice\n");
        return false;
    }

    vendor = pci->configRead16(kIOPCIConfigSpace, kIOPCIConfigVendorID);
    device = pci->configRead16(kIOPCIConfigSpace, kIOPCIConfigDeviceID);
    if (vendor != 0x8086 || device != 0xa368) {
        IOLog("DebXNUIntelLPSSProbe: refusing unexpected PCI ID %04x:%04x\n",
            vendor, device);
        return false;
    }

    /*
     * This first-stage probe deliberately does not enable bus mastering,
     * change PCI power state, reset the LPSS block, or write controller
     * registers. It accesses the already-enumerated BAR through IOPCIFamily's
     * read-only device-memory interface and reads three identification
     * registers.
     */
    bar0 = pci->getDeviceMemoryWithIndex(0);
    if (bar0 == NULL || bar0->getLength() < (DEBXNU_DW_IC_COMP_TYPE + sizeof(UInt32))) {
        IOLog("DebXNUIntelLPSSProbe: BAR0 absent or too small for component registers\n");
        return false;
    }

    status = pci->deviceMemoryRead32(0, DEBXNU_DW_IC_COMP_TYPE, &component_type);
    if (status != kIOReturnSuccess)
        goto read_failed;

    status = pci->deviceMemoryRead32(0, DEBXNU_DW_IC_COMP_VERSION, &component_version);
    if (status != kIOReturnSuccess)
        goto read_failed;

    status = pci->deviceMemoryRead32(0, DEBXNU_DW_IC_COMP_PARAM_1, &component_parameters);
    if (status != kIOReturnSuccess)
        goto read_failed;

    status = (IOReturn)debxnu_dw_i2c_decode_component(
        component_type, component_version, component_parameters, &snapshot);
    if (status != (IOReturn)DEBXNU_DW_I2C_DECODE_OK) {
        IOLog("DebXNUIntelLPSSProbe: unexpected DesignWare component type 0x%08x\n",
            component_type);
        return false;
    }

    IOLog("DebXNUIntelLPSSProbe: Intel LPSS I2C0 8086:a368 matched; "
          "DW_apb_i2c version=0x%08x tx_fifo=%u rx_fifo=%u; "
          "read-only probe complete (no controller registers written)\n",
          snapshot.component_version,
          snapshot.tx_fifo_depth,
          snapshot.rx_fifo_depth);

    registerService();
    return true;

read_failed:
    IOLog("DebXNUIntelLPSSProbe: component register read failed: 0x%x\n", status);
    return false;
}
