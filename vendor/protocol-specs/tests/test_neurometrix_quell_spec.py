# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Checks the Quell byte rotation and time-sync examples in the spec."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parent.parent / "device-specs/devices/neurometrix-quell.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def rotate_left(data: bytes, key: int) -> bytes:
    out = bytearray()
    for index, byte in enumerate(data):
        shift = (key + index) % 8
        out.append((byte << shift | byte >> (8 - shift)) & 0xFF)
    return bytes(out)


def test_rotation_examples() -> None:
    words = {bytes.fromhex(w) for w in DETAILS["commands"]["words"].values()}
    assert len(words) == 15 and all(len(w) == 4 for w in words)
    for example in DETAILS["rotation"]["examples"]:
        plain = bytes.fromhex(example["plain"])
        assert plain in words
        assert rotate_left(plain, example["key"]) == bytes.fromhex(example["sent"])


def test_time_sync_checksums() -> None:
    classic, second = (bytes.fromhex(x) for x in DETAILS["time_sync"]["examples"])
    assert (len(classic), len(second)) == (9, 13)
    for packet in (classic, second):
        assert packet[-1] == sum(packet[:-1]) % 256
        assert int.from_bytes(packet[:4], "little") == 1000
