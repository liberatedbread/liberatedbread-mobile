# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Decodes the Owlet Smart Sock 2 example packets with the spec's bit map."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parent.parent / "device-specs/devices/owlet-smart-sock-2.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
FIELDS = DETAILS["bit_map"]["fields"]


def decode(packet: bytes, field: str) -> int:
    value = 0
    for position, source in enumerate(FIELDS[field]["bits"]):
        if source != "-":
            byte, bit = (int(part) for part in source.split("."))
            value |= (packet[byte] >> bit & 1) << position
    return value


def test_examples_pass_the_checksum_and_decode() -> None:
    for example in DETAILS["examples"]:
        packet = bytes.fromhex(example["packet"])
        assert len(packet) == 26 and packet[0] in (0x02, 0x83, 0x84)
        assert packet[25] == (sum(packet[:25]) % 257 - 2) % 257
        for field in FIELDS.keys() & example.keys():
            assert decode(packet, field) == example[field], field


def test_every_permuted_bit_is_used_at_most_once() -> None:
    bits = [b for f in FIELDS.values() for b in f["bits"] if b != "-"]
    assert len(bits) == len(set(bits))
    assert all(2 <= int(b.split(".")[0]) <= 23 for b in bits)
