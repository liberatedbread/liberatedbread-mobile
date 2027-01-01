# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""easyTag's header: CRC and scrambling, for an invented address."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC_PATH = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "zhsunyco-easytag-esl.yaml"
DETAILS = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))["protocol_details"]


def crc16(data: bytes, polynomial: int) -> bytes:
    value = 0xFFFF
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = ((value << 1) ^ polynomial if value & 0x8000 else value << 1) & 0xFFFF
    return value.to_bytes(2, "big")


def test_header_vector():
    vectors = DETAILS["vectors"]
    size = vectors["picture_bytes"]
    plain = b"\xff\xfceasyTag" + bytes([98]) + size.to_bytes(4, "big")
    plain += ((size + 201) // 200).to_bytes(2, "big") + b"BT"
    plain += crc16(plain, 0x8005)
    assert plain.hex() == vectors["header_plain"]

    key = ord(DETAILS["scrambling"]["key_table"][98])
    for byte in bytes.fromhex(vectors["address"].replace(":", "")):
        key ^= byte
    assert f"{key:02x}" == str(vectors["key_byte"])
    sent = bytearray(byte ^ key for byte in plain)
    sent[9] = plain[9]
    assert sent.hex() == vectors["header_sent"]
