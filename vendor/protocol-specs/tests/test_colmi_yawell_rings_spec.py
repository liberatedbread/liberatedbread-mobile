"""Colmi rings: every fixed 16-byte command ends with a sum checksum."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/colmi-yawell-rings.yaml"))


def test_fixed_commands_have_a_valid_checksum():
    frames = [
        bytes(command["value"])
        for service in SPEC["services"]
        for char in service["characteristics"]
        if char["uuid"].startswith("6e400002")
        for command in char.get("commands", {}).values()
        if "value" in command
    ]
    assert frames
    for frame in frames:
        assert len(frame) == 16
        assert sum(frame[:15]) & 0xFF == frame[15], frame.hex(" ")
