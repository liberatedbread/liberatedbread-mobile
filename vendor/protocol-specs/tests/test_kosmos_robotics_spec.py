"""Check the frame checks of the Kosmos robot spec."""

from __future__ import annotations


from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/kosmos-robotics.yaml").read_text()
)


def commands() -> list[bytes]:
    return [
        bytes(cmd["value"])
        for service in SPEC["services"]
        for char in service.get("characteristics", [])
        for cmd in char.get("commands", {}).values()
        if "value" in cmd
    ]


def test_command_checks() -> None:
    framed = [value for value in commands() if value[0] == 0x55]
    assert framed
    for value in framed:
        assert value[1] == len(value) - 3, value.hex()
        assert value[-1] == sum(value[:-1]) & 0xFF, value.hex()
