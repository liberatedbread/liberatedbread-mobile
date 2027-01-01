"""The Daly vectors decode as the spec says, using only the standard library."""
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/daly-bms.yaml").read_text()
)
VECTORS = SPEC["protocol_details"]["test_vectors"]
CHARS = {c["uuid"][4:8]: c for s in SPEC["services"] for c in s["characteristics"]}


def crc16_modbus(data: bytes) -> bytes:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc.to_bytes(2, "little")


def test_every_fixed_request_carries_its_check():
    for name, command in CHARS["fff2"]["commands"].items():
        if "value" not in command:
            continue
        frame = bytes(command["value"])
        if frame[0] == 0xA5:
            assert len(frame) == 13 and frame[12] == sum(frame[:12]) & 0xFF, name
        else:
            assert frame[-2:] == crc16_modbus(frame[:-2]), name
    for vector in VECTORS["requests"]:
        command = CHARS["fff2"]["commands"][vector["command"]]
        assert bytes(command["value"]) == bytes.fromhex(vector["hex"])


def test_captured_runtime_reply_decodes():
    frame = bytes.fromhex(VECTORS["runtime_reply"]["hex"])
    assert len(frame) == frame[2] + 5 == 129
    assert frame[-2:] == crc16_modbus(frame[:-2])
    got = {}
    for field in CHARS["fff1"]["format"]:
        raw = frame[field["offset"] : field["offset"] + field["length"]]
        value = int.from_bytes(raw, field.get("endianness", "little"))
        got[field["name"]] = value * field.get("scale", 1) + field.get("value_offset", 0)
    want = VECTORS["runtime_reply"]["decodes_to"]
    pairs = {
        "pack_voltage": "pack_voltage_v",
        "current": "current_a",
        "state_of_charge": "state_of_charge_pct",
        "max_cell_voltage": "max_cell_v",
        "min_cell_voltage": "min_cell_v",
        "remaining_capacity": "remaining_capacity_ah",
        "cell_count": "cell_count",
        "temperature_1": "temperature_1_c",
        "charge_mosfet": "charge_mosfet",
        "discharge_mosfet": "discharge_mosfet",
        "cell_voltage_difference": "cell_difference_v",
    }
    for field, key in pairs.items():
        assert abs(got[field] - want[key]) < 1e-6, field
