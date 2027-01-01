"""Check both checksum forms of the OKIN bed commands."""

import pathlib

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/okin-smart-bed.yaml").read_text()
)


def commands(uuid):
    for service in SPEC["services"]:
        for characteristic in service["characteristics"]:
            if characteristic["uuid"].startswith(uuid):
                return {n: c["value"] for n, c in characteristic["commands"].items()}
    raise AssertionError(uuid)


def test_standard_box_checksum():
    for name, value in commands("00001001").items():
        assert value[2] == ~sum(value[4:]) & 0xFF, name
        assert value[4] == len(value) - 7, name


def test_older_box_checksum():
    for name, value in commands("0000ffe9").items():
        assert value[-1] == ~sum(value[:-1]) & 0xFF, name
