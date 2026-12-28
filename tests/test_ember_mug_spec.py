"""Independent checks of Ember Mug's documented temperature writes.

The encoder below is transcribed from the command parameter semantics in the
YAML using only the standard library. PyYAML is used only to read the spec.
No mug is contacted.
"""

import hashlib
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


def udsk(address: bytes) -> bytes:
    mixed = bytes([address[0], *(a ^ b for a, b in zip(address, address[1:], strict=False)), address[-1]])
    return hashlib.sha256(mixed).digest()[-13:] + mixed


def test_claim_key_is_computed_from_the_address(spec):
    claim = spec["protocol_details"]["claim"]
    example = claim["example"]
    assert udsk(bytes.fromhex(example["address"])).hex() == example["udsk"]
    assert example["udsk"].endswith(example["mixed"])
    assert len(claim["mixed"]) == 7
    # The vector published with python-ember-mug pull request 89: its last seven
    # bytes are the mixed address, so it can be checked without the address.
    published = bytes.fromhex("61a973d8efb8d0e569a59923793204931b3643cb")
    assert hashlib.sha256(published[13:]).digest()[-13:] == published[:13]


def test_claim_command_takes_the_whole_key(spec):
    command = characteristic(spec, "fc54000f-236c-4c94-8fa9-944a3e5353fa")["commands"]["set_udsk"]
    parameter = command["parameters"]["udsk_bytes"]
    assert (parameter["min_length"], parameter["max_length"]) == (20, 20)


def test_pairing_answers_agree(spec):
    device = spec["device"]
    assert device["pairing"]["required"] is True
    assert device["pairing"]["bonding"] == "required"
    assert device["pairing"]["enter_pairing_mode"]["required"] is True
    assert device["setup"]["methods"][0]["ble"]["pairing_required"] is True


def test_mug_3_reset_is_not_given_the_mug_2_hold(spec):
    holds = {p["name"]: p["hold_seconds"] for p in spec["device"]["setup"]["factory_reset"]["procedures"]}
    assert holds == {"Factory reset (Ember Mug 3)": 7, "Factory reset (Ember Mug 2)": 15}


def test_statistics_layout_reads_the_captured_records(spec):
    """The three records from the August capture, as printed in the spec."""
    packets = [
        bytes.fromhex("0100080005020000 0003fc"),
        bytes.fromhex("020010001507000000 03fc05000024ffffffff"),
        bytes.fromhex("040108ffffffff00050000"),
    ]
    formats = spec["payload_formats"]
    kinds = next(f for f in formats["StatisticsRecord"]["fields"] if f["name"] == "kind")["values"]
    types = formats["StatisticsPacket"]["fields"][0]["values"]
    char = characteristic(spec, "fc540013-236c-4c94-8fa9-944a3e5353fa")
    assert char["format"][0]["values"] == types
    assert all(p[0] in types and p[2] == len(p) - 3 for p in packets)

    whole, joined = packets[0][3:], packets[1][3:] + packets[2][3:]
    assert whole == bytes.fromhex(formats["StatisticsRecord"]["example"])
    assert kinds[whole[1]] == "liquid state changed"
    assert kinds[joined[1]] == "snapshot at the pour"
    assert int.from_bytes(whole[3:7], "big") == int.from_bytes(joined[3:7], "big") == 3
    battery = next(f for f in formats["StatisticsSnapshotFields"]["fields"] if f["name"] == "battery")
    start = 8 + battery["index"]
    assert int.from_bytes(joined[start:start + 2], "big") == 36
