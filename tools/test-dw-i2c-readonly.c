#include <assert.h>
#include <stdint.h>
#include <stdio.h>

#include "../drivers/i2c/designware/dw_i2c_readonly.h"

static void test_valid_snapshot(void)
{
    struct debxnu_dw_i2c_component_snapshot snapshot;
    const uint32_t parameters = ((7u - 1u) << 16) | ((8u - 1u) << 8);

    assert(debxnu_dw_i2c_decode_component(
        DEBXNU_DW_IC_COMP_TYPE_VALUE, 0x3131312au, parameters, &snapshot)
        == DEBXNU_DW_I2C_DECODE_OK);
    assert(snapshot.component_type == DEBXNU_DW_IC_COMP_TYPE_VALUE);
    assert(snapshot.component_version == 0x3131312au);
    assert(snapshot.component_parameters == parameters);
    assert(snapshot.tx_fifo_depth == 7);
    assert(snapshot.rx_fifo_depth == 8);
}

static void test_maximum_fifo_depths(void)
{
    struct debxnu_dw_i2c_component_snapshot snapshot;

    assert(debxnu_dw_i2c_decode_component(
        DEBXNU_DW_IC_COMP_TYPE_VALUE, 0, 0x00ffffffu, &snapshot)
        == DEBXNU_DW_I2C_DECODE_OK);
    assert(snapshot.tx_fifo_depth == 256);
    assert(snapshot.rx_fifo_depth == 256);
}

static void test_rejects_wrong_component_type(void)
{
    struct debxnu_dw_i2c_component_snapshot snapshot;

    assert(debxnu_dw_i2c_decode_component(
        0, 0, 0, &snapshot) == DEBXNU_DW_I2C_DECODE_BAD_COMPONENT_TYPE);
}

static void test_rejects_null_output(void)
{
    assert(debxnu_dw_i2c_decode_component(
        DEBXNU_DW_IC_COMP_TYPE_VALUE, 0, 0, 0)
        == DEBXNU_DW_I2C_DECODE_INVALID_ARGUMENT);
}

int main(void)
{
    test_valid_snapshot();
    test_maximum_fifo_depths();
    test_rejects_wrong_component_type();
    test_rejects_null_output();
    puts("DesignWare I2C read-only decoder tests: PASS (4 tests)");
    return 0;
}
