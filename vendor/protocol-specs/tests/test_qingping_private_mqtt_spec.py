# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the vendor's binary example, the version 2 reading and the Modbus CRC."""

from __future__ import annotations

import struct
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/qingping-private-mqtt.yaml").read_text())


def test_vendor_settings_packet():
    raw = bytes.fromhex(SPEC["payload_formats"]["BinaryFrame"]["example"])
    assert raw[:3] == b"CG\x32"
    assert int.from_bytes(raw[3:5], "little") == len(raw) - 7
    assert int.from_bytes(raw[-2:], "little") == sum(raw[:-2]) & 0xFFFF
    items, at = {}, 5
    while at < len(raw) - 2:
        size = int.from_bytes(raw[at + 1 : at + 3], "little")
        items[raw[at]] = raw[at + 3 : at + 3 + size]
        at += 3 + size
    assert at == len(raw) - 2
    assert int.from_bytes(items[0x04], "little") == 60
    assert int.from_bytes(items[0x05], "little") == 900


def test_version_2_reading():
    raw = bytes.fromhex(SPEC["payload_formats"]["SensorItemV2"]["example"])
    assert struct.unpack("<IBhHH", raw) == (1741312850, 4, 238, 166, 507)


def test_modbus_request_crc():
    frame = bytes.fromhex(SPEC["protocol_details"]["modbus"]["read_all"])
    crc = 0xFFFF
    for byte in frame[:-2]:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    assert crc.to_bytes(2, "little") == frame[-2:]
