"""Check block size, checksum and 7-bit packing of the Spark commands."""

import functools
import operator
import pathlib

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/positive-grid-spark.yaml"
    ).read_text()
)


def unpack(data):
    out = []
    for start in range(0, len(data), 8):
        top, *rest = data[start : start + 8]
        out += [byte | ((top >> bit) & 1) << 7 for bit, byte in enumerate(rest)]
    return out


def test_commands_are_well_formed():
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    for name, command in commands.items():
        frame = command["value"]
        assert frame[:6] == [0x01, 0xFE, 0, 0, 0x53, 0xFE], name
        assert frame[6] == len(frame), name
        chunk = frame[16:]
        assert (chunk[:2], chunk[-1]) == ([0xF0, 0x01], 0xF7), name
        assert chunk[3] == functools.reduce(operator.xor, chunk[6:-1], 0), name
    for number in range(4):
        data = commands[f"preset_{number + 1}"]["value"][22:-1]
        assert unpack(data) == [0, number]
