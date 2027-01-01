"""Layout vectors of the raymarine-wifish spec."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0

import struct
from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs" / "devices" / "raymarine-wifish.yaml"


def test_heartbeat_body_matches_its_layout():
    spec = yaml.safe_load(SPEC.read_text())
    body = spec["commands"]["heartbeat"]["body"]
    when = 1_700_000_000
    filled = body.replace("{state}", "01").replace("{time}", struct.pack("<q", when).hex())
    frame = bytes.fromhex(filled)
    expected = (0x270100, 37, 116, 0xDEADBEEF, 1, when, -1, -(2**31))
    assert len(frame) == 37
    assert struct.unpack("<IIIIBqqi", frame) == expected


def test_layouts_do_not_overlap_and_fit():
    sizes = {"PingSettings": 94, "SystemSettings": 562}
    for name, layout in yaml.safe_load(SPEC.read_text())["payload_formats"].items():
        end = 0
        for field in layout["fields"]:
            assert field["index"] >= end, (name, field["name"])
            end = field["index"] + field["length"]
        assert end <= sizes.get(name, 10_000), name
