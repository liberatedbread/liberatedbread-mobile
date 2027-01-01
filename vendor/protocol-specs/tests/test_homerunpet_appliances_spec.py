# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the homerunPET setup packet."""

from __future__ import annotations

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/homerunpet-appliances.yaml").read_text())


def test_setup_packet_example():
    raw = bytes.fromhex(SPEC["payload_formats"]["SetupPacket"]["example"])
    assert raw[:2] == bytes.fromhex("cc33")
    data = raw[5:-1]
    assert raw[2] == len(data) + 3
    numbers = int.from_bytes(raw[3:5], "big")
    assert (numbers >> 10, numbers >> 5 & 31, numbers & 31) == (1, 1, 1)
    assert raw[-1] == sum(raw[3:-1]) & 0xFF
