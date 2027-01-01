"""The Vitruvian sample vector decodes as little endian."""

import struct
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/vitruvian-cable-trainers.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_sample_decodes():
    sample = DETAILS["test_vectors"]["sample"]
    data = bytes.fromhex(sample["bytes"])
    ticks, left, _, left_force, right, _, right_force, status = struct.unpack("<IhhHhhHH", data)
    assert ticks == sample["ticks"]
    assert left / 10 == sample["left_position"]
    assert left_force / 100 == sample["left_force"]
    assert right / 10 == sample["right_position"]
    assert right_force / 100 == sample["right_force"]
    assert status == sample["status"]
