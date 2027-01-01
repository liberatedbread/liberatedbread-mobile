"""Polaroid instant cameras: message lengths and the Flip update checksum."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/polaroid-instant-cameras.yaml").read_text(encoding="utf-8")
)


def test_onestep_length_byte_matches_data():
    characteristic = SPEC["services"][0]["characteristics"][0]
    for name, command in characteristic["commands"].items():
        parts = command.get("value") or command["template"]
        size = 0
        for part in parts:
            kind = None
            if isinstance(part, str):
                kind = command["parameters"][part.strip("{}")]["type"]
            size += 2 if kind == "uint16" else 1
        assert parts[0] == 1, name
        assert parts[2] == size - 3, name


def test_flip_update_examples():
    examples = SPEC["protocol_details"]["flip_firmware"]["examples"]
    control, start = (bytes.fromhex(example["hex"]) for example in examples)
    assert control[2] == len(control) - 4
    assert sum(control) % 256 == 0
    assert start == b"\x00" + (1024).to_bytes(4, "little") + bytes([40])
