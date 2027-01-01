"""DiFluid frames: length byte and additive checksum, for the scale and the R2."""

from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).parents[1] / "device-specs/devices"


@pytest.mark.parametrize("stem", ["difluid-microbalance", "difluid-r2-extract"])
def test_every_command_has_a_valid_length_and_sum(stem):
    spec = yaml.safe_load((DEVICES / f"{stem}.yaml").read_text())
    commands = spec["services"][0]["characteristics"][0]["commands"]
    assert commands
    for name, command in commands.items():
        frame = command["value"]
        assert frame[:2] == [0xDF, 0xDF], name
        assert frame[4] == len(frame) - 6, name
        assert frame[-1] == sum(frame[:-1]) & 0xFF, name


def test_known_frames():
    spec = yaml.safe_load((DEVICES / "difluid-microbalance.yaml").read_text())
    commands = spec["services"][0]["characteristics"][0]["commands"]
    assert bytes(commands["tare"]["value"]).hex() == "dfdf03020101c5"
