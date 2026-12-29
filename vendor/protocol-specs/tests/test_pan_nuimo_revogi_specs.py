# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the Pantelligent, Revogi, Nuimo, Nautilus and Pacif-i specs."""

from __future__ import annotations

import re
import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def scan_method(spec: dict) -> dict:
    return spec["device"]["discovery"]["methods"][0]["ble"]


@pytest.mark.parametrize(
    ("raw", "celsius"), [("0000", 0), ("2003", 25), ("401f", 250), ("70fe", -12.5)]
)
def test_pantelligent_temperature(raw, celsius):
    # Signed: the fault values are the two ends of the int16 range.
    field = characteristic(load("pantelligent"), "66f90002")["format"][0]
    assert (field["type"], field["endianness"]) == ("int16", "little")
    assert set(field["no_reading"]["values"]) == {32767, -32768}
    assert struct.unpack("<h", bytes.fromhex("0080"))[0] in field["no_reading"]["values"]
    assert struct.unpack("<h", bytes.fromhex(raw))[0] * field["scale"] == celsius


def test_pantelligent_counter_repeats_every_five_seconds():
    spec = load("pantelligent")
    beat = spec["keep_alive"][0]
    command = characteristic(spec, beat["characteristic"][:8])["commands"][beat["command"]]
    assert beat["every_ms"] == 5000
    assert command["parameters"]["counter"]["auto"] == "sequence"


def revogi_check(frame: bytes) -> int:
    return (1 + sum(frame[2:-3])) & 0xFF


def test_revogi_check_rule_matches_packets_seen_on_a_bulb():
    examples = load("revogi-delite")["protocol_details"]["colour_frame"]["community_examples"]
    assert len(examples) == 3
    for text in examples.values():
        frame = bytes.fromhex(text)
        assert len(frame) == 17 and revogi_check(frame) == frame[-3]


def test_every_revogi_command_is_a_well_formed_frame():
    commands = characteristic(load("revogi-delite"), "0000fff3")["commands"]
    for name, command in commands.items():
        frame = bytes(command["value"])
        assert frame[0] == 0x0F and frame[-2:] == b"\xff\xff", name
        assert len(frame) == frame[1] + 4, name
        assert frame[-3] == revogi_check(frame), name
    assert bytes(commands["request_state"]["value"]).hex() == "0f050400000005ffff"
    assert commands["power_off"]["value"][7] == 0xFF
    assert commands["power_on"]["value"][7] == 0xFE


def test_revogi_factory_reset_is_advanced():
    commands = characteristic(load("revogi-delite"), "0000fff3")["commands"]
    assert commands["restore_defaults"]["advanced"] is True
    assert "erased" in commands["restore_defaults"]["advanced_reason"]
    assert not any(c.get("advanced") for n, c in commands.items() if n != "restore_defaults")


def test_revogi_does_not_claim_the_shared_service():
    spec = load("revogi-delite")
    assert "service_uuids" not in spec["device"]["identification"]
    pattern = re.compile(scan_method(spec)["local_name"]["value"])
    assert all(pattern.match(name) for name in spec["device"]["identification"]["local_names"])
    assert not pattern.match("DELIGHTFUL")


def picture(value: list) -> str:
    bits = int.from_bytes(bytes(value[:11]), "little")
    return "".join("#" if bits >> i & 1 else "." for i in range(81))


def test_nuimo_pictures_are_13_bytes_in_row_order():
    commands = characteristic(load("senic-nuimo"), "f29b1524")["commands"]
    assert picture(commands["show_all"]["template"]) == "#" * 81
    assert picture(commands["clear"]["value"]) == "." * 81
    cross = picture(commands["show_cross"]["template"])
    assert cross[1 * 9 + 1] == cross[1 * 9 + 7] == cross[4 * 9 + 4] == "#"
    assert cross == cross[::-1]
    for name in ("show_all", "show_check", "show_cross"):
        assert commands[name]["template"][11:] == ["{brightness}", "{duration}"]
        assert commands[name]["template"][10] <= 1, "only LED 81 is set in the last byte"


@pytest.mark.parametrize(("name", "matches"), [
    ("SCHWINN 170/270", True), ("Nautilus B616", True), ("NAUTILUS M7", True),
    ("Schwinn 570T", True), ("Nautilus 616", True), ("SCHWINN IC4", False), ("IC Bike", False),
])
def test_nautilus_names(name, matches):
    spec = load("nautilus-schwinn-consoles")
    assert bool(re.match(scan_method(spec)["local_name"]["value"], name)) is matches
    assert any(name.startswith(p) for p in spec["device"]["identification"]["local_name_prefixes"]) is matches


@pytest.mark.parametrize(("layout", "order", "expected"), [
    ("VersionA0Broadcast", "little", {"temperature": 36.8}),
    ("Version5aBroadcast", "big", {"temperature": 36.5, "highest_temperature": 36.8, "battery": 95, "mode": 2}),
])
def test_pacifi_broadcast_examples(layout, order, expected):
    form = load("pacifi-smart-pacifier")["payload_formats"][layout]
    payload = bytes.fromhex(form["example"])
    assert len(payload) == max(f["index"] + f["length"] for f in form["fields"])
    fields = {f["name"]: f for f in form["fields"]}
    for name, value in expected.items():
        field = fields[name]
        raw = int.from_bytes(payload[field["index"]:field["index"] + field["length"]], order, signed=True)
        assert round(raw * field.get("scale", 1), 1) == value, name


def test_pacifi_versions_are_told_apart_by_the_byte_after_the_shared_company_id():
    spec = load("pacifi-smart-pacifier")
    matchers = [m["ble"]["manufacturer_data"] for m in spec["device"]["discovery"]["methods"]]
    assert {m["company_id"] for m in matchers} == {0x0133}
    assert [m["pattern"] for m in matchers] == ["a0", "5a"]
    for matcher, form in zip(matchers, spec["payload_formats"].values(), strict=True):
        assert form["example"].startswith(matcher["pattern"])
    assert "manufacturer_data" not in spec["device"]["identification"], "the company ID is shared"


def test_twinkly_bluetooth_frame_types_follow_blufi():
    types = load("twinkly-lights")["protocol_details"]["bluetooth_provisioning"]["types"]
    control = {2: "08", 3: "0c", 4: "10", 5: "14", 8: "20", 9: "24"}
    data = {2: "09", 3: "0d"}
    assert set(types) == {f"{n << 2:02x}" for n in control} | {f"{n << 2 | 1:02x}" for n in data}
