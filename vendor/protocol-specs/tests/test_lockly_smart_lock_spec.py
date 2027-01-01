"""Check the checksum example of the Lockly spec."""

from __future__ import annotations


from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/lockly-smart-lock.yaml").read_text()
)


def crc8(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ (0x31 if crc & 0x80 else 0)) & 0xFF
    return crc


def find(node: object, key: str) -> str:
    if isinstance(node, dict):
        if key in node:
            return node[key]
        for value in node.values():
            if found := find(value, key):
                return found
    return ""


def test_checksum_example() -> None:
    data, want = find(SPEC["protocol_details"], "checksum_example").split(" gives ")
    assert crc8(bytes.fromhex(data)) == int(want, 16)
