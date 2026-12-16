#!/usr/bin/env python3
"""Validate the evidence-backed HP Pavilion Gaming 15-dk0xxx I2C profile."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import Any


PROFILE = Path(__file__).resolve().parents[1] / "config/platforms/hp-pavilion-gaming-15-dk0xxx.json"


def number(value: Any, name: str) -> int:
    if isinstance(value, bool):
        raise ValueError(f"{name} must be an integer, not bool")
    if isinstance(value, int):
        return value
    if isinstance(value, str):
        try:
            return int(value, 0)
        except ValueError as exc:
            raise ValueError(f"{name} is not a valid integer: {value!r}") from exc
    raise ValueError(f"{name} must be an integer or base-prefixed string")


def validate(data: dict[str, Any]) -> None:
    if data.get("schema_version") != 1:
        raise ValueError("unsupported schema_version")

    controller = data["i2c_controller"]
    if controller["kind"] != "intel-lpss-designware":
        raise ValueError("unexpected I2C controller kind")
    if number(controller["vendor_id"], "vendor_id") != 0x8086:
        raise ValueError("controller vendor ID does not match Intel")
    if number(controller["device_id"], "device_id") != 0xA368:
        raise ValueError("controller device ID does not match the captured 8086:a368")
    if number(controller["pci_match_value"], "pci_match_value") != 0xA3688086:
        raise ValueError("IOKit PCI match value is inconsistent")
    if number(controller["expected_component_type"], "expected_component_type") != 0x44570140:
        raise ValueError("unexpected DesignWare component signature")

    touchpad = data["touchpad"]
    if touchpad["acpi_path"] != r"\_SB.PCI0.I2C0.TPAD":
        raise ValueError("unexpected active touchpad ACPI path")
    if touchpad["hid"] != "ELAN0710" or touchpad["compatible_id"] != "PNP0C50":
        raise ValueError("touchpad HID/CID does not match the captured device")
    if number(touchpad["vendor_id"], "touchpad vendor_id") != 0x04F3:
        raise ValueError("touchpad vendor ID mismatch")
    if number(touchpad["product_id"], "touchpad product_id") != 0x30ED:
        raise ValueError("touchpad product ID mismatch")
    address = number(touchpad["i2c_address_7bit"], "I2C address")
    if not 0x08 <= address <= 0x77:
        raise ValueError("touchpad I2C address is outside the reserved-safe 7-bit range")
    if number(touchpad["bus_frequency_hz"], "I2C bus frequency") != 400_000:
        raise ValueError("touchpad bus frequency does not match the DSDT resource")

    hid_dsm = touchpad["hid_i2c_dsm"]
    if hid_dsm["uuid"] != "3cdff6f7-4267-4555-ad05-b30a3d8938de":
        raise ValueError("unexpected HID-over-I2C _DSM UUID")
    if number(hid_dsm["function_support_bitmap"], "HID-I2C _DSM function bitmap") != 0x03:
        raise ValueError("HID-over-I2C _DSM function bitmap does not advertise function 1")
    if number(hid_dsm["descriptor_register_function"], "HID descriptor _DSM function") != 1:
        raise ValueError("HID descriptor register must be returned by _DSM function 1")
    if number(hid_dsm["descriptor_register_address"], "HID descriptor register address") != 0x0001:
        raise ValueError("HID descriptor register address does not match the DSDT TPID row")

    interrupt = touchpad["interrupt"]
    acpi_irq = number(interrupt["acpi_interrupt_number"], "ACPI IRQ")
    linux_irq = number(interrupt["linux_irq_number"], "Linux IRQ")
    if acpi_irq != 74 or linux_irq != 74:
        raise ValueError("touchpad IRQ must match ACPI SBFI and captured Linux IRQ 74")
    if interrupt["acpi_resource_name"] != "SBFI":
        raise ValueError("active interrupt resource is not SBFI")
    if interrupt["linux_irq_domain"] != "IR-IO-APIC":
        raise ValueError("touchpad interrupt was not captured in the I/O APIC domain")
    if interrupt["trigger"] != "level" or interrupt["polarity"] != "active-high":
        raise ValueError("unexpected touchpad interrupt trigger or polarity")
    if interrupt["sharing"] != "exclusive" or interrupt["wake_capable"] is not True:
        raise ValueError("unexpected touchpad interrupt sharing/wake flags")

    alternate_gpio = touchpad["alternate_gpio_resource"]
    if alternate_gpio["selected_by_active_crs"] is not False:
        raise ValueError("alternate SBFG GPIO resource must remain marked inactive")


def main() -> int:
    try:
        data = json.loads(PROFILE.read_text(encoding="utf-8"))
        validate(data)
    except (OSError, json.JSONDecodeError, KeyError, TypeError, ValueError) as exc:
        print(f"HP Pavilion platform profile: FAIL: {exc}", file=sys.stderr)
        return 1

    controller = data["i2c_controller"]
    touchpad = data["touchpad"]
    print(
        "HP Pavilion platform profile: PASS "
        f"(PCI {controller['pci_address']} 8086:a368, "
        f"{touchpad['hid']} {touchpad['vendor_id']}:{touchpad['product_id']}, "
        f"I2C {touchpad['i2c_address_7bit']} at {touchpad['bus_frequency_hz']} Hz, "
        f"IRQ {touchpad['interrupt']['linux_irq_number']})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
