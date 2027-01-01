# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""The CMF Buds frames follow from the rules in the spec."""

from __future__ import annotations

from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/nothing-cmf-buds.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


@pytest.mark.parametrize("name", sorted(DETAILS["examples"]))
def test_length_and_crc(name):
    frame = bytes.fromhex(DETAILS["examples"][name])
    size = int.from_bytes(frame[5:7], "little")
    payload = frame[8 : 8 + size]
    assert frame[0] == 0x55
    assert len(frame) == 8 + size + 2
    # A request signs the whole frame. A reply signs only its payload.
    signed = frame[:-2] if name.endswith("_request") else payload
    assert crc16_modbus(signed) == int.from_bytes(frame[-2:], "little")
