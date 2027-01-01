# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Checksums of the RS-485 reset frames in the IAMMETER spec."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "iammeter-energy.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def crc16_modbus(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def test_reset_frames_carry_their_checksum():
    frames = DETAILS["modbus_rtu"]["energy_reset"]["frames"]
    assert len(frames) == 3
    for entry in frames:
        frame = bytes.fromhex(entry["frame"])
        assert crc16_modbus(frame[:-2]) == int.from_bytes(frame[-2:], "little")


def test_modbus_registers_do_not_overlap_and_fill_the_request():
    table = SPEC["protocol_details"]["modbus_tcp"]
    registers = table["registers"]
    for first, second in zip(registers, registers[1:], strict=False):
        assert first["offset"] + first["words"] <= second["offset"]
    asked = int.from_bytes(bytes.fromhex(table["request_example"])[-2:], "big")
    assert asked == registers[-1]["offset"] + registers[-1]["words"]
