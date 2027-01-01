# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the Atmotube PRO 2 history CRC, air layout and both particle encodings."""

from __future__ import annotations

import struct
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/atmotube-pro-2.yaml").read_text())


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x31) & 0xFF if crc & 0x80 else crc << 1
    return crc


def particles(raw):
    return float(raw & 0x7FFF) if raw & 0x8000 else raw / 10


def test_history_record():
    raw = bytes.fromhex(SPEC["payload_formats"]["HistoryRecord"]["example"])
    assert crc8(raw[:-1]) == raw[-1]
    _, blocks, when, temperature, humidity, pressure, battery, flags = struct.unpack_from(
        "<BBIhBIBH", raw
    )
    assert (when, temperature, humidity, pressure) == (1742478593, 2350, 45, 10132)
    assert (battery, flags) == (87, 0x3000)
    sizes = {0: 6, 1: 2, 2: 6, 3: 10, 4: 8, 5: 10}
    assert len(raw) == 16 + 1 + sum(n for bit, n in sizes.items() if blocks >> bit & 1)


def test_live_examples():
    details = SPEC["protocol_details"]
    air = struct.unpack("<hBIHHHHBH", bytes.fromhex(details["air_example"]["bytes"]))
    assert air[:8] == (2350, 45, 10132, 123, 456, 7, 800, 87)
    dust = struct.unpack_from("<HHH", bytes.fromhex(details["particle_example"]["bytes"]))
    assert [particles(v) for v in dust] == [4000.0, 12.5, 5.5]
