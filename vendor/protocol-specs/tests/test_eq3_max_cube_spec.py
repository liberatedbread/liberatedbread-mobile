"""Decode the MAX! Cube spec's own device list and radio frame."""

import base64
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/eq3-max-cube.yaml").read_text()
)
DETAILS = SPEC["protocol_details"]


def parse_device_list(blob: bytes) -> dict:
    devices = {}
    while blob:
        record, blob = blob[: blob[0] + 1], blob[blob[0] + 1 :]
        actual = (record[9] & 1) * 256 + record[10]
        if record[0] == 12:
            actual = (record[8] >> 7) * 256 + record[12]
        devices[record[1:4].hex()] = {
            "mode": record[6] & 3,
            "valve": record[7],
            "target": (record[8] & 0x3F) / 2,
            "actual": actual / 10,
        }
    return devices


def test_device_list_vector():
    blob = base64.b64decode(DETAILS["device_list_test_vector"]["base64"])
    assert parse_device_list(blob) == {
        "0a0b0c": {"mode": 1, "valve": 18, "target": 19.0, "actual": 21.0},
        "0a0b0d": {"mode": 0, "valve": 4, "target": 20.0, "actual": 21.9},
    }


def test_set_temperature_frame():
    vector = DETAILS["radio_frames"]["test_vector"]
    manual, celsius = 1, 19
    frame = bytes.fromhex("000440000000" + "0a0b0c" + "01") + bytes([manual << 6 | celsius * 2])
    assert frame.hex() == vector["hex"]
    line = f"s:{base64.b64encode(frame).decode()}\r\n"
    assert line == SPEC["commands"]["send_radio_frame"]["example_body"]
