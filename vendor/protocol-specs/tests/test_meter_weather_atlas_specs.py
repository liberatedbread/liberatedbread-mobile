# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the OWON, Skywatch and Atlas specs."""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
PACK = {"uint8": "B", "int8": "b", "uint16": "H", "int16": "h", "uint32": "I", "float32": "f"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def decode(char: dict, data: bytes) -> dict:
    out = {}
    for field in char["format"]:
        if field["type"] not in PACK:
            continue
        raw = struct.unpack_from("<" + PACK[field["type"]], data, field["offset"])[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        out[field["name"]] = field["values"][raw] if raw in field.get("values", {}) else raw * field.get("scale", 1)
    return out


def encode(command: dict, **values: float) -> bytes:
    out = b""
    for part in command.get("template", command.get("value")):
        if isinstance(part, int):
            out += bytes([part])
            continue
        name = part.strip("{}")
        param = command["parameters"][name]
        raw = round(values.get(name, param.get("default")) / param.get("scale", 1))
        out += struct.pack("<" + PACK[param["type"]], raw)
    return out


@pytest.mark.parametrize(("frame", "function", "prefix", "value"), [
    ("33f104005804", "Resistance", "mega", 1.112),
    ("2af10400692b", "Resistance", "kilo", 111.13),
    ("22f104009c2b", "Resistance", "none", 111.64),
    ("2bf104005609", "Resistance", "kilo", 2.390),
    ("22f004007b80", "DC voltage", "none", -1.23),
])
def test_owon_readings(frame, function, prefix, value):
    spec = load("owon-bluetooth-multimeter")
    got = decode(characteristic(spec, "0000fff4"), bytes.fromhex(frame))
    sign = -1 if got["negative"] == "yes" else 1
    assert (got["function"], got["prefix"], got["auto_range"]) == (function, prefix, "on")
    assert sign * got["digits"] / 10 ** got["decimal_places"] == pytest.approx(value)
    assert bytes.fromhex(frame).hex(" ") in spec["protocol_details"]["worked_examples"]["readings"]


def test_owon_over_range_and_flags():
    char = characteristic(load("owon-bluetooth-multimeter"), "0000fff4")
    assert decode(char, bytes.fromhex("27f10400ff7f"))["decimal_places"] == 7
    got = decode(char, bytes.fromhex("22f009000000"))
    assert (got["hold"], got["low_battery"], got["relative"], got["auto_range"]) == ("on", "yes", "off", "off")


def test_owon_recording_commands_are_16_bytes():
    commands = characteristic(load("owon-bluetooth-multimeter"), "0000fff1")["commands"]
    clock = encode(commands["set_recording_clock"], year=18, month=4, day=14, hour=17, minute=7, second=27)
    assert clock.hex(" ") == "2a 44 41 54 65 14 12 04 0e 11 07 1b 00 00 00 00"
    start = encode(commands["start_recording"], interval=10, count=10000)
    assert start == b"*RECOrd," + bytes.fromhex("0a00000010270000")


def test_owon_and_skywatch_do_not_claim_shared_services():
    for stem in ("owon-bluetooth-multimeter", "skywatch-bl"):
        device = load(stem)["device"]
        assert "service_uuids" not in device["identification"]
        assert all("service_uuids" not in m.get("ble", {}) for m in device["discovery"]["methods"])


@pytest.mark.parametrize(("uuid", "raw", "name", "value"), [
    ("2a70", "f401", "wind_speed", 5.0),
    ("2a6e", "0cfe", "temperature", -5.0),
    ("2a6f", "8813", "humidity", 50.0),
    ("2a6d", "02760f00", "pressure", 1013.25),
    ("2a7b", "fb", "dew_point", -5),
])
def test_skywatch_measurements(uuid, raw, name, value):
    got = decode(characteristic(load("skywatch-bl"), f"0000{uuid}"), bytes.fromhex(raw))
    assert got[name] == pytest.approx(value)


def test_skywatch_control_messages():
    spec = load("skywatch-bl")
    control = characteristic(spec, "495d0f12")
    offset = encode(control["commands"]["set_temperature_offset"], offset=-1)
    assert offset.hex(" ") in spec["protocol_details"]["device_control"]["examples"]
    assert encode(control["commands"]["set_pressure_offset"], offset=30)[5:] == struct.pack("<h", 30000)
    replies = next(f for f in control["format"] if f["name"] == "reply_to")["values"]
    for name, command in control["commands"].items():
        frame = encode(command, offset=0)
        assert frame[0] in replies, name
        assert (frame[1:5] == bytes(4)) is not name.startswith("compass"), name


def test_atlas_commands_carry_their_own_length_and_fit_one_packet():
    commands = characteristic(load("atlas-wristband"), "577f0002")["commands"]
    for name, command in commands.items():
        frame = encode(command, unix_time=1)
        assert frame[0] == 0 and len(frame) <= 20, name
        assert int.from_bytes(frame[1:3], "little") == len(frame) - 3, name
    assert encode(commands["vibrate"]) == encode(commands["find"])


def test_atlas_battery_reply():
    char = characteristic(load("atlas-wristband"), "577f0002")
    message = struct.pack("<BIffBBff", 2, 0x10, 0.75, 3.7, 1, 0, 0.5, 25.5)
    packet = bytes([0]) + struct.pack("<H", len(message)) + message[:17]
    assert packet[char["format_match"]["offset"]] == char["format_match"]["value"]
    got = decode(char, packet)
    assert got["battery"] == pytest.approx(75)
    assert got["battery_voltage"] == pytest.approx(3.7)
    assert (got["usb_power"], got["charging"]) == ("yes", "no")
