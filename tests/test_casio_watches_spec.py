"""Casio: the 11-byte time value."""

import datetime

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/casio-watches.yaml"))


def test_time_example():
    raw = bytes.fromhex(SPEC["protocol_details"]["time_example"].split(" is ")[0])
    when = datetime.datetime(int.from_bytes(raw[1:3], "little"), *raw[3:8])
    assert raw[0] == 0x09 and len(raw) == 11
    assert when == datetime.datetime(2026, 10, 25, 13, 55, 33)
    assert raw[8] == when.isoweekday()
