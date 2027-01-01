"""Check the length and CRC of the Growatt stick frame in the spec."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/growatt-inverter.yaml"


def modbus_crc(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def test_first_message_length_and_crc() -> None:
    spec = yaml.safe_load(SPEC.read_text())
    frame = bytes.fromhex(spec["protocol_details"]["stick_frame"]["example"])
    command = spec["services"][0]["characteristics"][0]["commands"]["send_key"]
    assert bytes(command["value"]) == frame
    assert int.from_bytes(frame[:2], "big") == len(frame) - 2
    encrypted = len(frame) - 10
    plain = int.from_bytes(frame[4:6], "big") - 2
    assert encrypted == (plain // 16 + 1) * 16
    assert modbus_crc(frame[:-2]) == int.from_bytes(frame[-2:], "big")
