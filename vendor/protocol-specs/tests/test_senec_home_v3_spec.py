# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Typed values of the SENEC spec."""

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "senec-home-v3.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def decode(raw):
    kind, _, value = raw.partition("_")
    if kind == "fl":
        return struct.unpack(">f", bytes.fromhex(value))[0]
    number = int(value, 16)
    bits = {"i1": 16, "i3": 32, "i8": 8}.get(kind)
    if bits and number >> (bits - 1):
        number -= 1 << bits
    return number


def test_value_examples():
    examples = DETAILS["value_encoding"]["examples"]
    assert examples
    for example in examples:
        assert decode(example["raw"]) == example["value"], example["raw"]
