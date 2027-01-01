# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Kuri's Bluetooth packets: length, numbering and CRC."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC_PATH = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "mayfield-kuri.yaml"
DETAILS = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))["protocol_details"]


def crc16(data: bytes, polynomial: int) -> bytes:
    value = 0xFFFF
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = ((value << 1) ^ polynomial if value & 0x8000 else value << 1) & 0xFFFF
    return value.to_bytes(2, "big")


def packet(data: bytes) -> str:
    return (data + crc16(data, 0x1021)).hex()


def test_get_version_packets():
    vectors = DETAILS["vectors"]
    text = vectors["get_version_text"].encode("ascii")
    chunks = [text[i : i + 17] for i in range(0, len(text), 17)]
    packets = [packet(len(text).to_bytes(2, "big"))]
    packets += [packet(bytes([number]) + chunk) for number, chunk in enumerate(chunks, 1)]
    assert packets == [str(item) for item in vectors["get_version_packets"]]
    assert packet(b"\x00") == vectors["acknowledge"]
