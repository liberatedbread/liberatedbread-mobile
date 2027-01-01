# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Recompute the XOR checksum of every nine-byte TEMPUR-Ergo frame."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs/devices/tempur-ergo-bed.yaml"


def test_every_frame_ends_with_the_xor_of_the_four_bytes_before_it():
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    frames = {
        name: bytes.fromhex(command["body"])
        for name, command in spec["commands"].items()
        if command["body"].startswith("33 05 32")
    }
    assert len(frames) == 18
    for name, frame in frames.items():
        assert len(frame) == 9, name
        assert frame[4] ^ frame[5] ^ frame[6] ^ frame[7] == frame[8], name
