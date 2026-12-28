"""Heated clothing: Lenz, Gerbing/Gyde and HOTWIRED/ADDHEAT wire formats.

The builders below follow the published field order with the standard library
only, and must reproduce the vectors the specs carry.
"""

import math
import re
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"


def load(name):
    return yaml.safe_load((DEVICES / f"{name}.yaml").read_text(encoding="utf-8"))


LENZ = load("lenz-heat-battery")
GERBING = load("gerbing-thermogauge")
HOTWIRED = load("hotwired-heated-gear")


def commands(spec):
    return {
        name: command
        for service in spec["services"]
        for char in service["characteristics"]
        for name, command in (char.get("commands") or {}).items()
    }


def fill(command, **values):
    if "value" in command:
        return bytes(command["value"])
    return bytes(values[b[1:-1]] if isinstance(b, str) else b for b in command["template"])


def lenz_record(command, heat, led_off, interval, on_minutes, off_minutes):
    return ",".join(str(v) for v in (command, heat, led_off, interval, on_minutes, off_minutes, 0, 0, 0))


def test_lenz_vectors_follow_the_field_order():
    for vector in LENZ["protocol_details"]["control_record"]["vectors"]:
        assert lenz_record(**vector["settings"]) == vector["text"]
    for vector in LENZ["protocol_details"]["legacy_packs"]["vectors"]:
        s = vector["settings"]
        assert f"0,{s['heat']},{s['led_off']}" == vector["text"]


def test_lenz_templates_emit_the_documented_text():
    cmds = commands(LENZ)
    assert fill(cmds["heat_off"]).decode("ascii") == lenz_record(0, 0, 0, 0, 1, 1)
    assert fill(cmds["flash_lights"]).decode("ascii") == lenz_record(4, 0, 0, 0, 1, 1)
    level = cmds["set_heat"]["parameters"]["level"]
    for raw in range(level["min"], level["max"] + 1):
        text = fill(cmds["set_heat"], level=raw).decode("ascii")
        assert text == lenz_record(0, raw - 48, 0, 0, 1, 1)
    interval = fill(cmds["set_heat_interval"], level=52, on_minutes=53, off_minutes=50)
    assert interval.decode("ascii") == lenz_record(0, 4, 0, 1, 5, 2)


def test_lenz_heat_entity_values_encode_to_ascii_digits():
    """The slider's 0-9 must reach the wire as text, by declared fields alone."""
    entity = next(e for e in LENZ["entities"] if e["platform"] == "number")
    command = commands(LENZ)[entity["commands"]["set_value"]]
    level = command["parameters"]["level"]
    for value in range(entity["min"], entity["max"] + 1, entity["step"]):
        raw = round((value - level.get("value_offset", 0)) / level.get("scale", 1))
        assert level["min"] <= raw <= level["max"]
        assert fill(command, level=raw).decode("ascii") == lenz_record(0, value, 0, 0, 1, 1)


def test_lenz_status_example_decodes():
    status = LENZ["payload_formats"]["PackStatus"]
    values = status["example"].split(status["delimiter"])
    decoded = {f["name"]: values[f["index"]] for f in status["fields"]}
    assert decoded["pack_name"][3] == "B"
    assert (decoded["heat_level"], decoded["battery"], decoded["interval_mode"]) == ("3", "85", "0")


@pytest.mark.parametrize(
    ("name", "wanted"),
    [
        ("LCBB0000000001", True),
        ("LAPA0000000001", True),
        ("LJGB0000000001", True),
        ("LHBB0000000001", False),
        ("LG TONE", False),
        ("LIFX Z", False),
        ("LFTB01-P-0001", False),
    ],
)
def test_lenz_name_matcher(name, wanted):
    matcher = LENZ["device"]["discovery"]["methods"][0]["ble"]["local_name"]
    assert bool(re.search(matcher["value"], name)) is wanted


def test_lenz_is_never_matched_by_the_heart_rate_uuids():
    method = LENZ["device"]["discovery"]["methods"][0]["ble"]
    assert "service_uuids" not in method
    assert "service_uuids" not in LENZ["device"]["identification"]
    assert all(not s["uuid"].startswith("0000180d") for s in LENZ["services"])


def test_gerbing_heat_commands_are_one_raw_byte():
    cmds = commands(GERBING)
    for channel in (1, 2):
        assert fill(cmds[f"heat_off_{channel}"]) == b"\x00"
        set_heat = cmds[f"set_heat_{channel}"]
        assert (set_heat["parameters"]["level"]["min"], set_heat["parameters"]["level"]["max"]) == (0, 100)
        assert fill(set_heat, level=55) == bytes([55])


def test_gerbing_heat_level_is_an_ordinary_slider():
    """A client puts no `advanced` command behind an entity control."""
    cmds = commands(GERBING)
    sliders = [e for e in GERBING["entities"] if e["platform"] == "number"]
    assert [e["name"] for e in sliders] == ["Heat Level 1", "Heat Level 2"]
    for entity in sliders:
        assert "advanced" not in cmds[entity["commands"]["set_value"]]


def test_gerbing_display_temperature_vectors():
    for vector in GERBING["protocol_details"]["temperature_control"]["vectors"]:
        assert math.ceil((vector["raw"] / 2 + 85) / 5) * 5 == vector["displayed"]


def test_gerbing_is_not_matched_by_a_service_snooz_also_advertises():
    device = GERBING["device"]
    assert "service_uuids" not in (device.get("identification") or {})
    assert "service_uuids" not in device["discovery"]["methods"][0]["ble"]


@pytest.mark.parametrize(
    ("name", "wanted"),
    [("Gerbing 12V", True), ("My Gyde", True), ("Snooz-0001", False)],
)
def test_gerbing_name_matcher(name, wanted):
    matcher = GERBING["device"]["discovery"]["methods"][0]["ble"]["local_name"]
    assert bool(re.search(matcher["value"], name)) is wanted


def test_hotwired_frame_and_battery_bits():
    set_heat = commands(HOTWIRED)["set_heat"]
    assert fill(set_heat, status=1, level=5).hex() == "aa01050000000055"
    # Bits 5-7 of the byte counted from the top, i.e. the low three.
    assert int(f"{0x14:08b}"[5:], 2) == 0x14 & 0x07 == 4


def test_gerbing_hardware_results():
    """From a 7V rev1 controller: battery notifies, heat and temperature do not."""
    chars = {c["uuid"][:8]: c for s in GERBING["services"] for c in s["characteristics"]}
    assert chars["00002a19"]["properties"] == ["read", "notify"]
    for heat in ("90759319", "80c37f00"):
        assert chars[heat]["properties"] == ["read", "write"]
        assert {c["verification"] for c in chars[heat]["commands"].values()} == {"confirmed"}
    for temperature in ("ab06bd91", "ab06bd92"):
        assert chars[temperature]["properties"] == ["read"]


def test_gerbing_says_a_lost_link_is_not_off():
    assert GERBING["protocol_details"]["link_loss"]["keeps_level"] is True
    detail = GERBING["device"]["safety_advisory"]["detail"]
    assert "does not turn the heat setting off" in " ".join(detail.split())
