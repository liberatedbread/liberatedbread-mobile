# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""The ATC_BLE_OEPL announcement: CRC-32 and field layout."""

from __future__ import annotations

import struct
import zlib
from pathlib import Path

import yaml

SPEC_PATH = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "atc-ble-oepl.yaml"
DETAILS = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))["protocol_details"]


def test_announce_vector():
    data = b"abc"
    fields = struct.pack("<BQIBBH", 0xFF, zlib.crc32(data), len(data), 0x20, 0, 0)
    assert (b"\x00\x64" + fields).hex(" ") == DETAILS["vectors"]["announce_abc"]["bytes"]
