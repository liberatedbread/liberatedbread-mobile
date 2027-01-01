"""Check the fixed blind commands against the stated checksum."""

import functools
import operator
import pathlib

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/neo-smart-blinds-blue.yaml"
    ).read_text()
)


def test_fixed_commands_carry_the_xor_checksum():
    commands = {
        name: command["value"]
        for service in SPEC["services"]
        for characteristic in service["characteristics"]
        for name, command in characteristic.get("commands", {}).items()
        if command.get("value", [0])[0] == 0x9A
    }
    assert {"open", "close", "stop"} <= set(commands)
    for name, value in commands.items():
        assert value[6] == functools.reduce(operator.xor, value[1:6]), name
