#ifndef DEBXNU_DW_I2C_READONLY_H
#define DEBXNU_DW_I2C_READONLY_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Synopsys DesignWare DW_apb_i2c component-identification registers.
 * These offsets are also used by the pinned VoodooI2C controller driver.
 */
#define DEBXNU_DW_IC_COMP_PARAM_1 0x0f4u
#define DEBXNU_DW_IC_COMP_VERSION 0x0f8u
#define DEBXNU_DW_IC_COMP_TYPE    0x0fcu
#define DEBXNU_DW_IC_COMP_TYPE_VALUE 0x44570140u

enum debxnu_dw_i2c_decode_status {
    DEBXNU_DW_I2C_DECODE_OK = 0,
    DEBXNU_DW_I2C_DECODE_INVALID_ARGUMENT = -1,
    DEBXNU_DW_I2C_DECODE_BAD_COMPONENT_TYPE = -2
};

struct debxnu_dw_i2c_component_snapshot {
    uint32_t component_type;
    uint32_t component_version;
    uint32_t component_parameters;
    uint16_t tx_fifo_depth;
    uint16_t rx_fifo_depth;
};

/*
 * Decode already-read component registers. This routine performs no MMIO and
 * has no hardware side effects; callers own all register access and bounds
 * checking. The DesignWare parameter fields encode FIFO depth minus one.
 */
int debxnu_dw_i2c_decode_component(
    uint32_t component_type,
    uint32_t component_version,
    uint32_t component_parameters,
    struct debxnu_dw_i2c_component_snapshot *snapshot);

#ifdef __cplusplus
}
#endif

#endif
