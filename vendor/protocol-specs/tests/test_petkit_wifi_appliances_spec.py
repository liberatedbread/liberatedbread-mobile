# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the PETKIT setup frame and its CRC."""

from __future__ import annotations

import json
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/petkit-wifi-appliances.yaml").read_text())


def test_setup_frame_example():
    raw = bytes.fromhex(SPEC["payload_formats"]["PetkitFrame"]["example"])
    size = int.from_bytes(raw[6:8], "little")
    data = raw[8 : 8 + size - 2]  # the length counts the checksum too
    assert raw[:4] == bytes.fromhex("fafcfd46") and raw[-1] == 0xFB
    assert len(raw) == 8 + size + 1
    assert json.loads(data) == {"key": 110}
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else crc << 1
    assert raw[4] & 0x10 and crc == int.from_bytes(raw[-3:-1], "little")
