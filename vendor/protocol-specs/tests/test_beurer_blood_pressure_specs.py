"""Beurer BM69 and BM92: the 0x2A35 record, and which side serves what."""

import re

import pytest

from catalogue import catalogue

MEASUREMENT = "00002a35-0000-1000-8000-00805f9b34fb"
CURRENT_TIME = "00001805-0000-1000-8000-00805f9b34fb"
SPECS = catalogue()
BM69 = SPECS["beurer-bm69-blood-pressure"]
BM92 = SPECS["beurer-series800-blood-pressure"]
WORKED = re.compile(r"Worked \(([^)]*)\): ((?:[0-9a-f]{2} )+)=")


def fields(spec):
    return {
        f["name"]: f
        for s in spec["services"]
        for c in s["characteristics"]
        if c["uuid"] == MEASUREMENT
        for f in c["format"]
    }


def number(record, field):
    return int.from_bytes(
        record[field["offset"] : field["offset"] + field["length"]],
        field.get("endianness", "little"),
    )


def sfloat(raw):
    mantissa, exponent = raw & 0xFFF, raw >> 12
    mantissa -= 0x1000 if mantissa & 0x800 else 0
    exponent -= 16 if exponent & 8 else 0
    return mantissa * 10.0**exponent


def worked_examples():
    rules = BM69["payload_formats"]["BloodPressureMeasurement"]["parse_rules"]
    found = (WORKED.match(rule) for rule in rules)
    return {m[1]: bytes.fromhex(m[2]) for m in found if m}


@pytest.mark.parametrize("spec", [BM69, BM92], ids=["bm69", "bm92"])
def test_pressures_decode_from_a_standard_record(spec):
    record = worked_examples()["every field"]
    layout = fields(spec)
    names = ("systolic_sfloat", "diastolic_sfloat", "map_sfloat")
    assert [sfloat(number(record, layout[n])) for n in names] == [120, 80, 93]


def test_bm92_fixed_offsets_match_the_full_record():
    record = worked_examples()["every field"]
    layout = fields(BM92)
    assert sfloat(number(record, layout["pulse_sfloat"])) == 72
    assert number(record, layout["year"]) == 2026
    assert number(record, layout["user_slot"]) == 2
    assert number(record, layout["status"]) & 0x04
    assert layout["status_high"]["offset"] + 1 == len(record)


def test_bm69_kpa_example_converts():
    record = worked_examples()["kPa"]
    layout = fields(BM69)
    assert record[0] & layout["flags_unit_kpa"]["mask"]
    names = ("systolic_sfloat", "diastolic_sfloat", "map_sfloat")
    mmhg = [sfloat(number(record, layout[n])) * 7.50061683 for n in names]
    assert mmhg == pytest.approx([120.0, 80.3, 93.0], abs=0.05)


@pytest.mark.parametrize("spec", [BM69, BM92], ids=["bm69", "bm92"])
def test_the_clock_is_the_phones_and_nobody_has_seen_it_used(spec):
    assert CURRENT_TIME not in {s["uuid"] for s in spec["services"]}
    (hosted,) = spec["client_hosted_services"]
    assert hosted["uuid"] == CURRENT_TIME
    assert hosted["requirement"] == hosted["link"] == "unknown"


def test_series_800_names_only_the_bm69():
    assert "Series 800" in BM69["device"]["aliases"]
    assert "Series 800" not in BM92["device"]["aliases"]
