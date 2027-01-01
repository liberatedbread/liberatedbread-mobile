# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Screen-flash packets of the Mellow spec."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "mellow-sous-vide.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def reflected_entry(index):
    for _ in range(8):
        index = (index >> 1) ^ 0xA001 if index & 1 else index >> 1
    return index


def test_flash_packets():
    for example in DETAILS["screen_flash"]["examples"]:
        packet = bytes.fromhex(example["packet"])
        assert packet[:9] == b"\x55" * 8 + b"\x2a"
        covered = packet[9:-2]
        assert covered[0] == len(covered) - 1
        crc = 0
        for byte in covered:
            crc = reflected_entry(byte ^ (crc >> 8)) ^ ((crc << 8) & 0xFFFF)
        assert crc == int.from_bytes(packet[-2:], "big")
