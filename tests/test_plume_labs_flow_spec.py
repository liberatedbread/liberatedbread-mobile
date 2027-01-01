"""Decode the example record of the Plume Flow."""

import pathlib
import struct

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/plume-labs-flow.yaml").read_text()
)


def test_example_record():
    record = bytes.fromhex(SPEC["payload_formats"]["Record"]["example"])
    kind, _, value, _, _, raw_type, count = struct.unpack_from("<BIfBBBB", record)
    assert (kind, value, raw_type, count) == (3, 12.5, 1, 2)
    assert struct.unpack_from("<2H", record, 13) == (300, 500)
    assert len(record) == 13 + count * 2
