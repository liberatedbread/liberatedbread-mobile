"""Check the frame sums of the LaserPecker spec."""

from __future__ import annotations


from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/laserpecker-engravers.yaml").read_text()
)


def commands() -> list[bytes]:
    return [
        bytes(cmd["value"])
        for service in SPEC["services"]
        for char in service.get("characteristics", [])
        for cmd in char.get("commands", {}).values()
        if "value" in cmd
    ]


def test_command_sums() -> None:
    framed = [value for value in commands() if value[:2] == b"\xaa\xbb"]
    assert framed
    for value in framed:
        assert value[2] == len(value) - 3, value.hex()
        assert int.from_bytes(value[-2:], "big") == sum(value[3:-2]), value.hex()
