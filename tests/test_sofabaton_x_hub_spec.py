"""Checksum vectors of the two SofaBaton specs."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0

from pathlib import Path

import yaml

DEVICES = Path(__file__).parents[1] / "device-specs" / "devices"


def low_sum(data: bytes) -> int:
    return sum(data) & 0xFF


def crc8(data: bytes) -> int:
    """CRC-8, polynomial 07, start 0."""
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ (0x07 if crc & 0x80 else 0)) & 0xFF
    return crc


def check(frame: bytes, checksum=low_sum):
    assert frame[:2] == b"\xa5\x5a"
    assert frame[2] == len(frame) - 5
    assert frame[-1] == checksum(frame[:-1])


def test_hub_frames():
    spec = yaml.safe_load((DEVICES / "sofabaton-x-hub.yaml").read_text())
    bodies = [c["body"] for c in spec["commands"].values() if "{" not in c["body"]]
    assert "A5 5A 00 C1 C0" in bodies
    for body in bodies:
        check(bytes.fromhex(body))


def test_remote_frames():
    """Commands whose name ends in _u3 are for the U3, which uses a CRC-8 and not a sum."""
    spec = yaml.safe_load((DEVICES / "sofabaton-u-remotes.yaml").read_text())
    commands = spec["services"][0]["characteristics"][1]["commands"]
    assert any(name.endswith("_u3") for name in commands)
    for name, command in commands.items():
        check(bytes(command["value"]), crc8 if name.endswith("_u3") else low_sum)
