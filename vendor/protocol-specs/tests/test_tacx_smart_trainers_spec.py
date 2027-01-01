# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the fixed Tacx frames: length, page bytes and XOR."""

from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs/devices/tacx-smart-trainers.yaml"


def test_fixed_frames_end_with_the_xor_of_the_rest():
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    commands = next(
        c["commands"] for s in spec["services"] for c in s["characteristics"] if "commands" in c
    )
    for name in ("set_slope_flat", "start_calibration"):
        frame = bytes(commands[name]["value"])
        assert frame[:2] == b"\xa4\x09"
        assert len(frame) == frame[1] + 4
        assert frame[12] == reduce(xor, frame[:12])
    flat = bytes(commands["set_slope_flat"]["value"])
    assert int.from_bytes(flat[9:11], "little") == (0 + 200) * 100
