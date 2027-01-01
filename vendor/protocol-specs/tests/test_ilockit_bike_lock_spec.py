"""Check the CRC of the fixed ILOCKIT messages in the spec."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/ilockit-bike-lock.yaml"


def crc16(data: bytes) -> bytes:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc.to_bytes(2, "little")


def test_plain_messages_end_in_their_crc() -> None:
    spec = yaml.safe_load(SPEC.read_text())
    plain = spec["services"][2]["characteristics"][0]["commands"]
    assert len(plain) == 4
    for command in plain.values():
        message = bytes(command["value"])
        assert crc16(message[:-2]) == message[-2:]
