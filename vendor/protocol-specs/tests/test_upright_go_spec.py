"""Upright GO: the saved angles change byte order between GO 1 and GO 2."""

import struct

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/upright-go.yaml"))
CHARS = {c["uuid"][4:8]: c for s in SPEC["services"] for c in s["characteristics"]}


def decode(char: str, data: bytes) -> list[int]:
    return [
        struct.unpack_from((">" if f["endianness"] == "big" else "<") + "h", data, f["offset"])[0]
        for f in CHARS[char]["format"]
        if f["type"] == "int16"
    ]


def test_both_examples_give_the_same_angles():
    assert decode("aab3", bytes.fromhex("012cff9c")) == [300, -100]
    assert decode("bac2", bytes.fromhex("002c019cff")) == [300, -100]


def test_start_on_one_model_is_not_clear_by_accident():
    go1, go2 = CHARS["aab1"]["commands"], CHARS["bac1"]["commands"]
    assert go1["start_calibration"]["value"] == go2["clear_calibration"]["value"] == [1]
    assert go2["clear_calibration"]["advanced"] is True
