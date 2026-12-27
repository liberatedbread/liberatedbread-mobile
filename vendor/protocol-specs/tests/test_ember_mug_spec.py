"""Independent checks of Ember Mug's documented temperature writes.

The encoder below is transcribed from the command parameter semantics in the
YAML using only the standard library. PyYAML is used only to read the spec.
No mug is contacted.
"""

from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs" / "devices" / "ember-mug.yaml"
TARGET_UUID = "fc540003-236c-4c94-8fa9-944a3e5353fa"
LIQUID_LEVEL_UUID = "fc540005-236c-4c94-8fa9-944a3e5353fa"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def characteristic(spec: dict, uuid: str) -> dict:
    return next(
        item
        for service in spec["services"]
        for item in service["characteristics"]
        if item["uuid"] == uuid
    )


def encode_target_celsius(command: dict, celsius: float) -> bytes:
    parameter = command["parameters"]["target_temp_raw"]
    raw = round(celsius / parameter["scale"])
    assert parameter["min"] <= raw <= parameter["max"]
    width = int(parameter["type"].removeprefix("uint")) // 8
    encoded = raw.to_bytes(width, parameter["endianness"])
    assert command["template"] == ["{target_temp_raw}"]
    return encoded


def test_target_temperature_is_one_scaled_little_endian_parameter(spec):
    command = characteristic(spec, TARGET_UUID)["commands"]["set_target_temp"]
    assert command["template"] == ["{target_temp_raw}"]
    assert command["parameters"] == {
        "target_temp_raw": {
            "type": "uint16",
            "endianness": "little",
            "scale": 0.01,
            "unit": "C",
            "min": 4900,
            "max": 6300,
            "description": command["parameters"]["target_temp_raw"]["description"],
        }
    }


def test_target_temperature_reproduces_hardware_vector(spec):
    command = characteristic(spec, TARGET_UUID)["commands"]["set_target_temp"]
    assert encode_target_celsius(command, 56.50) == bytes.fromhex("12 16")
    assert encode_target_celsius(command, 49) == bytes.fromhex("24 13")
    assert encode_target_celsius(command, 63) == bytes.fromhex("9c 18")


def test_temperature_control_off_is_a_distinct_constant_write(spec):
    commands = characteristic(spec, TARGET_UUID)["commands"]
    assert commands["set_target_temp_off"]["value"] == [0, 0]

    target = next(
        entity
        for entity in spec["entities"]
        if entity.get("state_characteristic") == TARGET_UUID
        and entity["platform"] == "number"
    )
    assert target["commands"]["set_value"] == "set_target_temp"
    assert (target["min"], target["max"], target["unit"]) == (49, 63, "C")

    control = next(entity for entity in spec["entities"] if entity["name"] == "Temperature Control")
    assert control["commands"] == {"turn_off": "set_target_temp_off"}


def test_liquid_level_is_not_presented_as_a_fill_percentage(spec):
    assert characteristic(spec, LIQUID_LEVEL_UUID)["format"] == [
        {"offset": 0, "length": 1, "name": "liquid_level", "type": "uint8"}
    ]
    assert not any(
        entity.get("state_characteristic") == LIQUID_LEVEL_UUID
        for entity in spec["entities"]
    )
