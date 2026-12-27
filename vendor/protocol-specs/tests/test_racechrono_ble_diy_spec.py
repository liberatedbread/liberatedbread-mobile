"""Decode the RaceChrono DIY examples from the fields the spec declares."""

from datetime import datetime, timedelta
from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parent.parent / "device-specs/devices/racechrono-ble-diy.yaml").read_text(
        encoding="utf-8"
    )
)
CHARS = {c["uuid"][4:8]: c for c in SPEC["services"][0]["characteristics"]}


def raw(field, data):
    chunk = data[field["offset"] : field["offset"] + field["length"]]
    value = int.from_bytes(chunk, field.get("endianness", "little"), signed=field["type"].startswith("int"))
    if mask := field.get("mask"):
        value = (value & mask) // (mask & -mask)
    return value


def decode(char, data):
    out = {}
    for field in CHARS[char]["format"]:
        value, hidden = raw(field, data), field.get("no_reading", {})
        if value in hidden.get("values", {}) or any(value & bit for bit in hidden.get("bits", {})):
            out[field["name"]] = None
        else:
            out[field["name"]] = value * field.get("scale", 1) + field.get("value_offset", 0)
    return out


def test_gps_example():
    example = SPEC["protocol_details"]["examples"]["gps"]
    data = bytes.fromhex(example["bytes"])
    assert len(data) == 20
    assert decode("0003", data) == pytest.approx(example["values"])


def test_unknown_and_coarse_values_are_not_shown_as_readings():
    data = bytes.fromhex("000000" "3f" "7fffffff" "7fffffff" "ffff" "8e10" "ffff" "ff" "ff")
    out = decode("0003", data)
    for name in ("satellites", "latitude", "longitude", "altitude", "speed", "bearing", "hdop", "vdop"):
        assert out[name] is None, name


def test_date_example():
    example = SPEC["protocol_details"]["examples"]["date_and_hour"]
    gps = bytes.fromhex(SPEC["protocol_details"]["examples"]["gps"]["bytes"])
    out = decode("0004", bytes.fromhex(example["bytes"]))
    assert out["sync"] == decode("0003", gps)["sync"]
    years, rest = divmod(out["date_and_hour"], 8928)
    months, rest = divmod(rest, 744)
    when = datetime(2000 + years, 1 + months, 1) + timedelta(hours=rest)
    assert when == datetime(2026, 12, 25, 14) and example["time"].startswith("2026-12-25, 14:00")


def test_filter_and_messages_use_opposite_byte_orders():
    assert CHARS["0001"]["format"][0]["endianness"] == "little"
    assert CHARS["0002"]["commands"]["allow_one"]["template"][3:] == ["{id_3}", "{id_2}", "{id_1}", "{id_0}"]
