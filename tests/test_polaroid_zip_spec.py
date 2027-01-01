"""Polaroid Zip: the print_ready example follows from the template."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/polaroid-zip.yaml").read_text(encoding="utf-8")
)


def test_print_ready_example_matches_template():
    command = SPEC["commands"]["print_ready"]
    frame = bytearray()
    for part in command["template"]:
        if isinstance(part, int):
            frame.append(part)
            continue
        name = part.strip("{}")
        if name == "image_size":
            frame += (1024).to_bytes(3, command["parameters"][name]["endianness"])
        else:
            frame.append(command["parameters"][name]["default"])
    assert frame.hex() == SPEC["protocol_details"]["test_vectors"][0]["hex"]
    assert len(frame) == 17
