# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Modbus RTU checksums of the Sungrow spec."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "sungrow-winet.yaml").read_text(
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


def test_vendor_frames_carry_their_checksum():
    vectors = DETAILS["rtu_vectors"]
    assert vectors
    for vector in vectors:
        for key in ("request", "reply"):
            frame = bytes.fromhex(vector[key])
            assert crc16_modbus(frame[:-2]) == int.from_bytes(frame[-2:], "little"), vector[key]
