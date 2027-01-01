# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Radio frame and Bluetooth checksum of the Typhur Sync Gold spec."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "typhur-sync-gold.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def crc16(data, poly, start):
    crc = start
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ poly if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def test_radio_example():
    example = DETAILS["probe_radio"]["example"]
    frame = bytes.fromhex(example["frame"])
    assert len(frame) == DETAILS["probe_radio"]["frame_length"]
    assert crc16(frame[:22], 0x8005, 0) == int.from_bytes(frame[22:], "big")
    assert frame[:3].hex() == example["probe_id"]
    assert bool(frame[4] & 0x08) is example["in_base"]
    inside = [int.from_bytes(frame[i : i + 2], "little") / 100 for i in range(6, 16, 2)]
    assert inside == example["inside_c"]
    assert int.from_bytes(frame[16:18], "little") / 10 == example["air_c"]
    assert int.from_bytes(frame[18:20], "little") / 100 == example["battery_v"]
    assert int.from_bytes(frame[20:22], "little") == example["counter"]


def test_bluetooth_checksum_example():
    example = DETAILS["bluetooth"]["checksum_example"]
    assert crc16(bytes.fromhex(example["covered"]), 0x1021, 0xFFFF) ^ 0xFFFF == int(
        example["crc"], 16
    )
