"""Pins for the Insta360 camera spec."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "insta360-camera.yaml"


def commands():
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    found = {}
    for service in spec["services"]:
        for characteristic in service.get("characteristics", []):
            found.update(characteristic.get("commands") or {})
    return found


def test_go3_battery_read_is_advanced_because_the_code_is_gyro_calibration_elsewhere():
    # Code 0x19 reads the battery on a GO 3 but is CALIBRATE_GYRO in the vendor table,
    # so on another model the "battery" button may run a calibration.
    command = commands()["framed_get_battery_go3"]
    assert command["template"][12] == 0x19
    assert command["advanced"] is True
    assert "calibration" in command["advanced_reason"]
