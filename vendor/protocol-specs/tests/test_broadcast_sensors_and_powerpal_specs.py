# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the Teltonika EYE Sensor, RainPoint HCS048B and Powerpal specs."""

from __future__ import annotations

from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


# Which flag bit says that a field is present, and which fields are signed.
EYE_FLAG = {"temperature": 0, "humidity": 1, "movement": 4, "pitch": 5, "roll": 5, "battery_voltage": 7}
EYE_SIGNED = {"temperature", "pitch", "roll"}


def eye(data: bytes) -> dict:
    fields = load("teltonika-eye-sensor")["payload_formats"]["EyeSensorBroadcast"]["fields"]
    assert data[0] == 1
    flags, at, out = data[1], 2, {}
    for field in fields[2:]:
        name = field["name"]
        if not flags >> EYE_FLAG[name] & 1:
            continue
        raw = int.from_bytes(data[at:at + field["length"]], "big", signed=name in EYE_SIGNED)
        at += field["length"]
        out[name] = raw * field.get("scale", 1) + field.get("value_offset", 0)
    assert at == len(data)
    return out | {"magnet": bool(flags >> 2 & 1 and flags >> 3 & 1), "battery_low": bool(flags >> 6 & 1)}


def test_eye_sensor_vendor_example():
    spec = load("teltonika-eye-sensor")
    want = spec["protocol_details"]["worked_example"]
    assert want["data"] == spec["payload_formats"]["EyeSensorBroadcast"]["example"]
    got = eye(bytes.fromhex(want["data"]))
    assert got["temperature"] == pytest.approx(want["temperature_c"])
    assert got["humidity"] == want["humidity_percent"]
    assert got["movement"] & 0x7FFF == want["movement_count"]
    assert bool(got["movement"] >> 15) is want["moving"]
    assert (got["pitch"], got["roll"]) == (want["pitch_degrees"], want["roll_degrees"])
    assert got["battery_voltage"] == want["battery_mv"]
    assert (got["magnet"], got["battery_low"]) == (want["magnet_detected"], want["battery_low"])


def test_eye_sensor_leaves_out_fields_that_are_off():
    # Humidity, a detected magnet and low battery only.
    assert eye(bytes.fromhex("014e12")) == {"humidity": 18, "magnet": True, "battery_low": True}


def test_eye_sensor_company_id():
    data = load("teltonika-eye-sensor")["device"]["identification"]["manufacturer_data"]
    assert data["company_id"] == int(data["company_id_hex"], 16) == int.from_bytes(bytes.fromhex("9a08"), "little")


def test_eye_sensor_matcher_checks_the_version_byte():
    # 0x089A is every Teltonika product; the version byte after it is what says EYE.
    spec = load("teltonika-eye-sensor")
    matcher = spec["device"]["discovery"]["methods"][0]["ble"]["manufacturer_data"]
    assert matcher["company_id"] == 2202
    assert matcher.get("match", "prefix") == "prefix" and matcher["pattern"] == "01"
    example = bytes.fromhex(spec["payload_formats"]["EyeSensorBroadcast"]["example"])
    assert example.startswith(bytes.fromhex(matcher["pattern"]))


def rainpoint(data: bytes) -> dict:
    fields = {f["name"]: f for f in load("rainpoint-hcs048b")["payload_formats"]["FlowMeterBroadcast"]["fields"]}
    out = {"battery_low": bool(data[fields["status"]["index"]] & 0x20)}
    for marker, value, byte in (("session", "last_session", 0x9F), ("today", "today", 0xCB), ("total", "total", 0xB3)):
        from_end = 24 - fields[f"{marker}_marker"]["index"]
        assert data[-from_end] == byte
        start = len(data) - 24 + fields[value]["index"]
        out[value] = int.from_bytes(data[start:start + 4], "little") * fields[value]["scale"]
    return out


@pytest.mark.parametrize("extra", [b"", b"\x00"])
def test_rainpoint_example_with_and_without_the_stray_byte(extra):
    spec = load("rainpoint-hcs048b")
    want = spec["protocol_details"]["worked_example"]
    data = bytes.fromhex(spec["payload_formats"]["FlowMeterBroadcast"]["example"])
    assert len(data) == 24
    got = rainpoint(data[:9] + extra + data[9:])
    assert got["last_session"] == pytest.approx(want["last_session_l"])
    assert got["today"] == pytest.approx(want["today_l"])
    assert got["total"] == pytest.approx(want["total_l"])
    assert got["battery_low"] is want["battery_low"]


def test_rainpoint_low_battery_bit():
    data = bytearray.fromhex(load("rainpoint-hcs048b")["payload_formats"]["FlowMeterBroadcast"]["example"])
    data[4] = 0x35
    assert rainpoint(bytes(data))["battery_low"]


def test_powerpal_pairing_code():
    unlock = characteristic(load("powerpal"), "59da0011")["commands"]["unlock"]
    code = unlock["parameters"]["code"]
    assert unlock["template"] == ["{code}"] and code["type"] == "uint32"
    assert (123123).to_bytes(4, code["endianness"]).hex() == "f3e00100"


def test_powerpal_unlock_runs_on_every_connection():
    spec = load("powerpal")
    unlock = characteristic(spec, "59da0011")["commands"]["unlock"]
    assert unlock["parameters"]["code"]["source"] == "credential:pairing_code"
    first = spec["initialization"][0]
    assert first["characteristic"] == characteristic(spec, "59da0011")["uuid"]
    assert first.get("when", "connect") == "connect"
    # The code differs per unit, so the step cannot carry fixed bytes.
    assert "write" not in first
    assert "credential:pairing_code" in first["description"]


def test_powerpal_measurement():
    spec = load("powerpal")
    want = spec["protocol_details"]["worked_example"]
    data = bytes.fromhex(want["data"])
    got = {
        f["name"]: int.from_bytes(data[f["offset"]:f["offset"] + f["length"]], f["endianness"])
        for f in characteristic(spec, "59da0001")["format"]
    }
    assert got == {"time": want["time"], "pulses": want["pulses"]}
    assert got["pulses"] * 60000 / (1 * 1000) == 240


def test_powerpal_does_not_offer_its_cloud_key():
    spec = load("powerpal")
    for prefix in ("59da0009", "59da0010"):
        assert "commands" not in characteristic(spec, prefix)
        assert not any(e["state_characteristic"].startswith(prefix) for e in spec["entities"])
