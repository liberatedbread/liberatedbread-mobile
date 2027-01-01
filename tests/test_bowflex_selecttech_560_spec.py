#!/usr/bin/env python3
"""Independent checks of the BowFlex SelectTech 560 spec (stdlib + yaml only).

The spec's value formats and commands come from static analysis of the vendor
app and have never been tried on a sensor. The checks here:

- every UUID is canonical lowercase and the GATT table is the thirteen
  characteristics on one vendor service;
- the RFC 4122 version-1 timestamps the spec quotes are reproduced with the
  standard library's ``uuid`` module, including the claim that the
  challenge-key characteristic is about fourteen months newer than the rest;
- the 16 weight steps are internally consistent (lb to kg);
- the formats and commands are exactly those the app decodes and sends, every
  command is advanced and only "reported", and the characteristics the app
  never uses declare nothing;
- no entity or initialization is declared, the challenge key's value is not
  printed, and no vendor codename survives in the spec or its page.
"""

import datetime
import re
import uuid
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs/devices/bowflex-selecttech-560.yaml"
DOC_PATH = ROOT / "docs/devices/bowflex-selecttech-560.md"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
DETAILS = SPEC["protocol_details"]

SERVICE = "47b4f720-b4b1-11e3-821e-0002a5d5c51b"
CHALLENGE = "41447ab0-063a-11e5-a6c0-1697f925ec7b"
CANONICAL = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
)
# RFC 4122 epoch for version-1 timestamps (100 ns ticks).
GREGORIAN = datetime.datetime(1582, 10, 15, tzinfo=datetime.timezone.utc)


def v1_date(value):
    u = uuid.UUID(value)
    assert u.version == 1, f"{value} is not a version-1 UUID"
    return (GREGORIAN + datetime.timedelta(microseconds=u.time // 10)).date()


def vendor_service():
    (svc,) = [s for s in SPEC["services"] if s["uuid"] == SERVICE]
    return svc


def test_one_vendor_service_with_thirteen_characteristics():
    assert [s["uuid"] for s in SPEC["services"]] == [SERVICE]
    chars = vendor_service()["characteristics"]
    uuids = [c["uuid"] for c in chars]
    assert len(uuids) == 13 and len(set(uuids)) == 13
    for value in [SERVICE, *uuids]:
        assert CANONICAL.match(value), value
    # Twelve share the service's node; only the challenge key does not.
    off_base = [u for u in uuids if not u.endswith("-0002a5d5c51b")]
    assert off_base == [CHALLENGE]


def test_characteristics_are_named_by_role():
    names = {c["name"] for c in vendor_service()["characteristics"]}
    assert names == {
        "App command", "Battery state", "Challenge key", "Countdown",
        "Event", "Idle timeout", "Play sound", "Position", "Rep count",
        "Selected weight", "Set-start countdown", "Sleep timeout",
        "Sound state",
    }


def test_no_vendor_codename_in_spec_or_page():
    """The app's internal codename may appear only inside its package ID."""
    for path in (SPEC_PATH, DOC_PATH):
        text = path.read_text(encoding="utf-8")
        text = text.replace("com.veuxlabs.titan.android", "<package>")
        assert not re.search(r"titan", text, re.IGNORECASE), path.name


def test_uuid_generation_dates_reproduce():
    vectors = DETAILS["uuid_generation"]["vectors"]
    assert vectors
    for vec in vectors:
        assert vec["version"] == 1
        assert v1_date(vec["uuid"]).isoformat() == vec["generated_utc_date"]


def test_every_base_uuid_predates_the_challenge_key_by_over_a_year():
    challenge = v1_date(CHALLENGE)
    others = [
        c["uuid"] for c in vendor_service()["characteristics"]
        if c["uuid"] != CHALLENGE
    ] + [SERVICE]
    dates = [v1_date(u) for u in others]
    assert all(datetime.date(2014, 3, 1) <= d <= datetime.date(2014, 6, 30) for d in dates)
    newest = max(dates)
    # "about fourteen months" in the spec: 11 to 15 months is the honest band.
    gap_days = (challenge - newest).days
    assert 330 <= gap_days <= 460, gap_days
    assert 13 <= round((challenge - v1_date(SERVICE)).days / 30.44) <= 15


def test_weight_steps_are_consistent():
    steps = DETAILS["weight_steps"]
    lb, kg = steps["lb"], steps["kg"]
    assert len(lb) == len(kg) == 16
    assert lb[0] == 5 and lb[-1] == 60
    assert lb == sorted(lb) and kg == sorted(kg)
    for pounds, kilos in zip(lb, kg, strict=True):
        # Printed values are rounded, and a few are off by up to ~0.3 kg.
        assert abs(pounds * 0.45359237 - kilos) <= 0.35, (pounds, kilos)


# What the app's code does with each characteristic: (properties it relies on,
# command names, format field names). Anything else in the spec is invented.
APP_USE = {
    "App command": (["write"], {
        "start_set", "stop_set", "count_flash_on", "count_flash_off",
        "countdown_started", "go_to_sleep", "stay_awake"}, []),
    "Battery state": (["read", "notify"], set(), ["battery_state"]),
    "Challenge key": (["write"], set(), []),
    "Countdown": (["write"], {"set_countdown"}, []),
    "Event": (["notify"], set(), ["event"]),
    "Idle timeout": (["write"], {"set_idle_timeout"}, []),
    "Play sound": (["write"], {"play_sound"}, []),
    "Position": ([], set(), ["position_raw"]),
    "Rep count": (["notify"], set(), ["rep_count"]),
    "Selected weight": (["read", "notify"], set(), ["selected_weight_step"]),
    "Set-start countdown": ([], set(), []),
    "Sleep timeout": ([], set(), []),
    "Sound state": ([], set(), []),
}


def by_name(name):
    (char,) = [c for c in vendor_service()["characteristics"] if c["name"] == name]
    return char


def test_nothing_is_invented():
    """No opcode, parser, entity or initialization the app does not evidence."""
    for char in vendor_service()["characteristics"]:
        properties, commands, fields = APP_USE[char["name"]]
        assert char["properties"] == properties, char["name"]
        assert set(char.get("commands", {})) == commands, char["name"]
        assert [f["name"] for f in char.get("format", [])] == fields, char["name"]
        assert "format_match" not in char, char["name"]
    for key in ("commands", "entities", "initialization", "payload_formats"):
        assert key not in SPEC, key


def test_every_command_is_advanced_and_only_reported():
    seen = 0
    for char in vendor_service()["characteristics"]:
        for name, command in char.get("commands", {}).items():
            seen += 1
            assert command["advanced"] is True, name
            assert command["advanced_reason"], name
            assert command["verification"] == "reported", name
    assert seen == 10


def test_command_codes_and_value_widths():
    codes = {n: c["value"] for n, c in by_name("App command")["commands"].items()}
    # Code 3 is undefined in the app.
    assert codes == {
        "start_set": [1], "stop_set": [2], "count_flash_on": [4],
        "count_flash_off": [5], "countdown_started": [6],
        "go_to_sleep": [7], "stay_awake": [8],
    }
    for char, command in (("Countdown", "set_countdown"),
                          ("Idle timeout", "set_idle_timeout"),
                          ("Play sound", "play_sound")):
        (param,) = by_name(char)["commands"][command]["parameters"].values()
        assert (param["type"], param["endianness"]) == ("uint16", "little"), char


def test_value_tables():
    (event,) = by_name("Event")["format"]
    assert event["values"] == {
        1: "single_press", 2: "double_press", 3: "envelope_definition_start",
        4: "envelope_definition_done", 5: "factory_reset", 6: "going_to_sleep",
        7: "triple_press", 8: "idle_timeout",
    }
    (battery,) = by_name("Battery state")["format"]
    assert battery["values"] == {0: "ok", 1: "low"}
    (weight,) = by_name("Selected weight")["format"]
    assert (weight["offset"], weight["length"], weight["mask"]) == (0, 1, 0x0F)
    assert weight["values"] == {
        i: f"{lb} lb" for i, lb in enumerate(DETAILS["weight_steps"]["lb"])
    }
    # A high-nibble bit is never a 560 setting.
    assert list(weight["no_reading"]["bits"]) == [0xF0]


def test_identify_only_untested_and_no_actuation():
    device = SPEC["device"]
    assert device["integration"] == "identify_only"
    assert device["testing"]["status"] == "untested"
    assert device["pairing"]["required"] == "unknown"
    # The app's write is known; whether the sensor enforces it is not, and the
    # spec says the value is left out.
    handshake = DETAILS["challenge_handshake"]
    assert handshake["status"] == "reported"
    assert handshake["key_length_bytes"] == 20
    assert "Whether the sensor checks the key" in handshake["unknown"]
    assert "deliberately omitted" in handshake["known"]
    assert "key" not in handshake and "value" not in handshake
    # The selector is mechanical: no weight-change command exists to flag
    # advanced, and test_nothing_is_invented shows none is declared.
    assert "NO ACTUATION" in device["notes"]


def test_shared_suffix_is_never_a_matcher():
    ident = SPEC["device"]["identification"]
    assert ident["service_uuids"] == [SERVICE]
    for method in SPEC["device"]["discovery"]["methods"]:
        assert method["verification"] == "reported"  # app scan filter, never captured
        for value in method["ble"].get("service_uuids", []):
            assert value == SERVICE
