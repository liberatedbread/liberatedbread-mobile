"""COROS PACE 3: the checksum is the sum of the payload, without the header."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/coros-pace-3.yaml"))


def checksum_ok(frame: bytes) -> bool:
    return sum(frame[2:-1]) & 0xFF == frame[-1]


def test_recorded_examples_follow_the_frame_rule():
    for name, text in SPEC["protocol_details"]["examples"].items():
        assert checksum_ok(bytes.fromhex(text)), name


def test_commands_follow_the_frame_rule():
    frames = [
        bytes(command["value"])
        for service in SPEC["services"]
        for char in service["characteristics"]
        for command in char.get("commands", {}).values()
        if "value" in command
    ]
    assert frames
    for frame in frames:
        assert checksum_ok(frame), frame.hex(" ")
