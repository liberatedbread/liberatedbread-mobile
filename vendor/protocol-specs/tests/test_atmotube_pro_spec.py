# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Decode the vendor's published Atmotube PRO advertisement."""

from __future__ import annotations

import struct
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/atmotube-pro.yaml").read_text())


def characteristic(prefix):
    return next(
        c
        for s in SPEC["services"]
        for c in s.get("characteristics", [])
        if c["uuid"].startswith(prefix)
    )


def test_vendor_advertisement_decodes():
    raw = bytes.fromhex(SPEC["payload_formats"]["Advertisement"]["example"])
    voc, _, humidity, temperature, pressure, status, battery = struct.unpack(">HHBbIBB", raw)
    assert (voc, humidity, temperature, pressure) == (217, 43, 25, 101319)
    assert (status, battery) == (0x41, 53)
    scan = bytes.fromhex(SPEC["payload_formats"]["ScanResponse"]["example"])
    assert struct.unpack(">HHH", scan[:6]) == (4, 5, 6)


def test_particle_scale_matches_the_vendor_values():
    fields = characteristic("db450005")["format"][:3]
    raw = bytes.fromhex("ad0300a30000e30000")
    values = [
        round(int.from_bytes(raw[f["offset"] : f["offset"] + 3], "little") * f["scale"], 2)
        for f in fields
    ]
    assert values == [9.41, 1.63, 2.27]
