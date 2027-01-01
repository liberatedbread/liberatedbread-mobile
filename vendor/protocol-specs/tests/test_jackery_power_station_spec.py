"""Check the example frame of the Jackery spec."""

from __future__ import annotations

import json
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/jackery-power-station.yaml").read_text()
)


def crc16(data: bytes, poly: int, *, reflected: bool) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte if reflected else byte << 8
        for _ in range(8):
            if reflected:
                crc = (crc >> 1) ^ (poly if crc & 1 else 0)
            else:
                crc = ((crc << 1) ^ (poly if crc & 0x8000 else 0)) & 0xFFFF
    return crc


def find_example(node: object) -> str:
    if isinstance(node, dict):
        if "example" in node and "hex" in node["example"]:
            return node["example"]["hex"]
        for value in node.values():
            if found := find_example(value):
                return found
    return ""


def test_example_frame() -> None:
    frame = bytes.fromhex(find_example(SPEC["protocol_details"]))
    assert crc16(frame[:-2], 0xA001, reflected=True) == int.from_bytes(frame[-2:], "little")
    length = frame[5]
    assert json.loads(frame[6 : 6 + length]) == {"oac": 1}
