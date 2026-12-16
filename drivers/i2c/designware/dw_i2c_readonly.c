#include "dw_i2c_readonly.h"

int
debxnu_dw_i2c_decode_component(
    uint32_t component_type,
    uint32_t component_version,
    uint32_t component_parameters,
    struct debxnu_dw_i2c_component_snapshot *snapshot)
{
    struct debxnu_dw_i2c_component_snapshot decoded;

    if (snapshot == 0)
        return DEBXNU_DW_I2C_DECODE_INVALID_ARGUMENT;

    if (component_type != DEBXNU_DW_IC_COMP_TYPE_VALUE)
        return DEBXNU_DW_I2C_DECODE_BAD_COMPONENT_TYPE;

    decoded.component_type = component_type;
    decoded.component_version = component_version;
    decoded.component_parameters = component_parameters;
    decoded.tx_fifo_depth =
        (uint16_t)(((component_parameters >> 16) & 0xffu) + 1u);
    decoded.rx_fifo_depth =
        (uint16_t)(((component_parameters >> 8) & 0xffu) + 1u);

    *snapshot = decoded;
    return DEBXNU_DW_I2C_DECODE_OK;
}
