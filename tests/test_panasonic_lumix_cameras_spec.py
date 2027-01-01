"""Build the LUMIX location packet of the stated example."""

import pathlib
import struct

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/panasonic-lumix-cameras.yaml"
    ).read_text()
)


def test_location_packet():
    vector = SPEC["protocol_details"]["location_vector"]
    assert vector["input"] == "Unix time 1700000000, 52.5200000 N, 13.4050000 E, 34 m"
    packet = struct.pack(
        "<IiiHBB", 1_700_000_000 - 315_964_800, 525_200_000, 134_050_000, 34, 0x41, 0
    )
    assert packet == bytes.fromhex(vector["bytes"])
