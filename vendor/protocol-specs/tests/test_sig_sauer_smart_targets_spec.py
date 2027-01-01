"""Frame vectors of the sig-sauer-smart-targets spec."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0

import binascii
import json
from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs" / "devices" / "sig-sauer-smart-targets.yaml"


def test_every_frame_holds_json_and_the_right_crc():
    spec = yaml.safe_load(SPEC.read_text())
    commands = spec["services"][1]["characteristics"][0]["commands"]
    for command in commands.values():
        frame = bytes(command["value"])
        text = frame[3:-3]
        assert frame[:3] == bytes([1, 0, len(text)]) and frame[-1] == 4
        assert "d" in json.loads(text)
        assert int.from_bytes(frame[-3:-1], "big") == binascii.crc_hqx(text, 0x1572)
    assert json.loads(bytes(commands["keep_alive"]["value"])[3:-3]) == {"d": 1}
