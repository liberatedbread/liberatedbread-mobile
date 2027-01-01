# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the length and checksum of the Theragun commands."""

from __future__ import annotations

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SPEC = yaml.safe_load((ROOT / "device-specs/devices/therabody-theragun.yaml").read_text())


def characteristic(prefix):
    return next(
        c
        for s in SPEC["services"]
        for c in s.get("characteristics", [])
        if c["uuid"].startswith(prefix)
    )


def test_commands_follow_the_frame():
    for name, command in characteristic("0000ffe2")["commands"].items():
        frame = bytes(command["value"])
        assert frame[0] == 0xAA and frame[3] == len(frame) - 4, name
        assert frame[1] == sum(frame[2:]) & 0xFF, name


def test_speed_commands_carry_their_speed():
    commands = characteristic("0000ffe2")["commands"]
    for speed in (1750, 2100, 2400):
        frame = bytes(commands[f"speed_{speed}"]["value"])
        assert int.from_bytes(frame[4:6], "big") == speed
