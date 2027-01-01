"""Frame vectors of the samsung-galaxy-buds spec."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0

import binascii
from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs" / "devices" / "samsung-galaxy-buds.yaml"


def test_every_frame_has_the_right_length_and_crc():
    commands = yaml.safe_load(SPEC.read_text())["commands"]
    assert commands["noise_control_off"]["value"][3:5] == [0x78, 0]
    for command in commands.values():
        frame = bytes(command["value"])
        assert frame[0] == 0xFD and frame[-1] == 0xDD
        payload = len(frame) - 7
        assert int.from_bytes(frame[1:3], "little") & 0x3FF == payload + 3
        crc = binascii.crc_hqx(frame[3:-3], 0)
        assert int.from_bytes(frame[-3:-1], "little") == crc
