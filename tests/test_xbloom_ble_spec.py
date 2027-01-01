# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Frames of the xBloom spec."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "xbloom-ble.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def crc16_kermit(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8408 if crc & 1 else crc >> 1
    return crc


def test_every_command_is_a_whole_frame():
    known = {int(row["code"]) for row in DETAILS["codes"]}
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    for name, command in commands.items():
        frame = bytes(command["value"])
        assert frame[:2] == b"\x58\x01", name
        assert int.from_bytes(frame[3:5], "little") in known, name
        assert int.from_bytes(frame[5:9], "little") == len(frame), name
        assert crc16_kermit(frame[:-2]) == int.from_bytes(frame[-2:], "little"), name
