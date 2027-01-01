# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the frame, CRC and live layout of the Viatom oximeters."""

from __future__ import annotations

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/viatom-o2ring.yaml").read_text())


def characteristic(prefix):
    return next(
        c
        for s in SPEC["services"]
        for c in s.get("characteristics", [])
        if c["uuid"].startswith(prefix)
    )


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else crc << 1
    return crc


def test_requests_follow_the_frame():
    for name, command in characteristic("8b00ace7")["commands"].items():
        frame = bytes(command["value"])
        assert frame[0] == 0xAA and frame[1] ^ frame[2] == 0xFF, name
        assert int.from_bytes(frame[5:7], "little") == len(frame) - 8, name
        assert crc8(frame[:-1]) == frame[-1], name


def test_live_reply_fields_fill_the_content():
    replies = characteristic("0734594a")
    length = replies["format_match"]["value"]
    covered = {
        i for f in replies["format"] for i in range(f["offset"], f["offset"] + f["length"])
    }
    assert covered == set(range(7, 7 + length))
