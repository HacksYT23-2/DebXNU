#!/usr/bin/env python3
"""Regression tests for the HP Pavilion platform profile."""

from __future__ import annotations

import copy
import importlib.util
import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PROFILE = ROOT / "config/platforms/hp-pavilion-gaming-15-dk0xxx.json"
VALIDATOR = ROOT / "tools/validate-hp-platform-profile.py"

spec = importlib.util.spec_from_file_location("hp_profile_validator", VALIDATOR)
assert spec is not None and spec.loader is not None
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class HPPlatformProfileTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.profile = json.loads(PROFILE.read_text(encoding="utf-8"))

    def test_checked_in_profile_is_valid(self) -> None:
        module.validate(self.profile)

    def test_rejects_wrong_pci_device(self) -> None:
        data = copy.deepcopy(self.profile)
        data["i2c_controller"]["device_id"] = "0xa369"
        with self.assertRaisesRegex(ValueError, "device ID"):
            module.validate(data)

    def test_rejects_wrong_touchpad_hid(self) -> None:
        data = copy.deepcopy(self.profile)
        data["touchpad"]["hid"] = "ELAN2097"
        with self.assertRaisesRegex(ValueError, "HID/CID"):
            module.validate(data)

    def test_rejects_wrong_hid_descriptor_register(self) -> None:
        data = copy.deepcopy(self.profile)
        data["touchpad"]["hid_i2c_dsm"]["descriptor_register_address"] = "0x0002"
        with self.assertRaisesRegex(ValueError, "descriptor register address"):
            module.validate(data)

    def test_rejects_wrong_hid_dsm_uuid(self) -> None:
        data = copy.deepcopy(self.profile)
        data["touchpad"]["hid_i2c_dsm"]["uuid"] = "00000000-0000-0000-0000-000000000000"
        with self.assertRaisesRegex(ValueError, "_DSM UUID"):
            module.validate(data)

    def test_rejects_irq_mismatch(self) -> None:
        data = copy.deepcopy(self.profile)
        data["touchpad"]["interrupt"]["linux_irq_number"] = 16
        with self.assertRaisesRegex(ValueError, "IRQ"):
            module.validate(data)

    def test_rejects_active_alternate_gpio_resource(self) -> None:
        data = copy.deepcopy(self.profile)
        data["touchpad"]["alternate_gpio_resource"]["selected_by_active_crs"] = True
        with self.assertRaisesRegex(ValueError, "SBFG GPIO"):
            module.validate(data)

    def test_rejects_non_400khz_bus(self) -> None:
        data = copy.deepcopy(self.profile)
        data["touchpad"]["bus_frequency_hz"] = 100000
        with self.assertRaisesRegex(ValueError, "bus frequency"):
            module.validate(data)


if __name__ == "__main__":
    unittest.main(verbosity=2)
