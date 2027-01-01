"""The 16-byte BTNC header."""

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/macrovideo-v380-camera.yaml").read_text(encoding="utf-8")
)


def test_example_header_follows_the_layout():
    raw = bytes.fromhex(SPEC["protocol_details"]["frame"]["example"]["hex"])
    magic, action, session, flags, length, message, parts, part, zero = struct.unpack(
        "<4sBBBHHHHB", raw[:16]
    )
    assert (magic, action, session, flags) == (b"BTNC", 1, 0, 0)
    assert (length, message, parts, part, zero) == (9, 1, 1, 1, 0)
    assert len(raw) == 16 + length
    notify = SPEC["services"][0]["characteristics"][1]
    for field in notify["format"]:
        assert field["offset"] + field["length"] <= 15
