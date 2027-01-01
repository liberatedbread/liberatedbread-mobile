"""Ray-Ban Meta Gen 2: encrypted frame padding."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/ray-ban-meta-gen2.yaml").read_text(encoding="utf-8")
)


def pad(data: bytes) -> bytes:
    count = 16 - len(data) % 16
    return data + bytes([0xC0 + count]) * count


def test_padding_example():
    example = SPEC["protocol_details"]["encrypted_frame"]["example"]
    assert pad(bytes.fromhex(example["plain"])).hex() == example["padded"]
    # A full block still gets a whole block of padding.
    assert pad(bytes(16))[16:] == b"\xd0" * 16
