# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the Huepar, UNI-T, Tramex and Hioki specs."""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
PACK = {"uint8": "B", "uint16": "H", "uint32": "I"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def decode(char: dict, data: bytes) -> dict:
    out = {}
    for field in char["format"]:
        if field["type"] == "string":
            out[field["name"]] = data[field["offset"]:][:field["length"]].decode("ascii")
            continue
        order = ">" if field.get("endianness") == "big" else "<"
        raw = struct.unpack_from(order + PACK[field["type"]], data, field["offset"])[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        out[field["name"]] = field.get("values", {}).get(raw, raw)
    return out


def matches(char: dict, data: bytes) -> bool:
    return data[char["format_match"]["offset"]] == char["format_match"]["value"]


def huepar_frame(command: dict, **values: int) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = []
    for part in command["template"]:
        if isinstance(part, int):
            out.append(part)
        elif command["parameters"][part.strip("{}")].get("auto") == "checksum":
            out.append(sum(out[1:]) & 0xFF)
        else:
            out.append(values[part.strip("{}")])
    return bytes(out)


def test_huepar_commands_match_the_app():
    commands = characteristic(load("huepar-s60-bt"), "0000fff2")["commands"]
    app = {
        "measure": "f104010106", "start_continuous": "f101010204", "stop_continuous": "f104030007",
        "back": "f104000105", "get_status": "f102020105", "angle_on": "f102030106",
        "angle_off": "f102030005", "get_version": "f1030306",
    }
    fixed = {name: huepar_frame(c).hex() for name, c in commands.items() if "value" in c}
    assert fixed == app


def test_huepar_warns_that_the_laser_fires_remotely():
    advisory = load("huepar-s60-bt")["device"]["safety_advisory"]
    assert advisory["severity"] == "caution"
    assert "eyes" in advisory["summary"]
    assert "Class 2" in advisory["detail"]


def test_huepar_settings():
    commands = characteristic(load("huepar-s60-bt"), "0000fff2")["commands"]
    assert huepar_frame(commands["set_mode"], value=2) == huepar_frame(commands["start_continuous"])
    assert huepar_frame(commands["set_reference"], value=3).hex() == "f101020306"
    assert huepar_frame(commands["set_unit"], value=5).hex() == "f101030509"
    assert huepar_frame(commands["get_history"], count=20).hex() == "f103011418"


def test_huepar_reading():
    spec = load("huepar-s60-bt")
    frame = bytes.fromhex(spec["payload_formats"]["Reading"]["example"])
    char = characteristic(spec, "0000fff1")
    assert matches(char, frame)
    assert sum(frame[1:-1]) & 0xFF == frame[-1]
    assert int.from_bytes(frame[3:5], "big") == len(frame) - 6
    got = decode(char, frame)
    assert got["digits"] / 10 ** got["decimal_places"] == pytest.approx(12.345)
    assert (got["mode"], got["value_kind"], got["value_coding"]) == ("Distance", "Result", "positive")


@pytest.mark.parametrize("frame", [
    "f10402000501300030 39a5",  # continuous, without a mode or tag
    "f102020005500301010060",  # status
    "f1020100041064100a89",  # angle
    "f10404001c" + "00" * 28 + "24",  # the LDM-GQ block
    "f104000105",  # echo of back
    # an area: two sides and a result
    "f10401001101032130000bb82130000fa03130002ee0" + "00",
])
def test_huepar_other_messages_are_not_read_as_a_distance(frame):
    assert not matches(characteristic(load("huepar-s60-bt"), "0000fff1"), bytes.fromhex(frame))


def test_huepar_stop_echo_ends_before_the_first_field():
    spec = load("huepar-s60-bt")
    echo = characteristic(spec, "0000fff2")["commands"]["stop_continuous"]["value"]
    assert len(echo) <= min(f["offset"] for f in characteristic(spec, "0000fff1")["format"])


def test_unit_reading():
    char = characteristic(load("uni-t-environmental-meters"), "0000ff02")
    body = bytes.fromhex("aabb100134") + b"  45.6" + bytes([0, 0, 0, 0x32, 0x30, 0x08])
    frame = body + sum(body).to_bytes(2, "big")
    assert len(frame) == 19 == frame[2] + 3
    assert matches(char, frame)
    got = decode(char, frame)
    assert (got["quantity"], float(got["reading"]), got["reading_unit"], got["showing"]) == (
        "Humidity", 45.6, "%RH", "maximum")


def test_unit_commands_carry_their_sum():
    commands = characteristic(load("uni-t-environmental-meters"), "0000ff01")["commands"]
    assert bytes(commands["hold"]["value"]).hex(" ") == "aa bb 04 30 42 01 db"
    for name, command in commands.items():
        frame = bytes(command["value"])
        assert frame[:4].hex() == "aabb0430" and sum(frame[:5]) == int.from_bytes(frame[5:], "big"), name


def test_unit_other_layouts_are_contiguous_and_not_decoded_as_text_readings():
    spec = load("uni-t-environmental-meters")
    value = characteristic(spec, "0000ff02")["format_match"]["value"]
    for name, start, length, third in (("UT372DReading", 4, 35, 0x20), ("UT325FReading", 5, 36, 0x00)):
        for field in spec["payload_formats"][name]["fields"]:
            assert field["index"] == start, (name, field["name"])
            start += field["length"]
        assert start == length
        assert value != third


def test_tramex_logger_broadcast():
    layout = load("tramex-moisture-meters")["payload_formats"]["LoggerBroadcast"]
    data = bytes.fromhex(layout["example"])
    fields = {f["name"]: f for f in layout["fields"]}

    def value(name):
        field = fields[name]
        raw = int.from_bytes(data[field["index"]:field["index"] + field["length"]], "little")
        return raw * field["scale"] + field.get("value_offset", 0)

    assert value("humidity") == pytest.approx(50, abs=0.05)
    assert value("temperature") == pytest.approx(42.5, abs=0.05)
    assert 65535 * fields["humidity"]["scale"] == pytest.approx(100, abs=1e-3)
    assert 65535 * fields["temperature"]["scale"] == pytest.approx(175, abs=1e-3)
    assert data[20] & 0x0F == 1 and (data[20] >> 4) * 5 == 20
    assert data[25] & 0x7F == 100 and data[25] & 0x80


def test_hioki_commands_are_lines_of_text():
    commands = characteristic(load("hioki-z3210-instruments"), "78b028ce")["commands"]
    for name, command in commands.items():
        text = bytes(command["value"]).decode("ascii")
        assert text.endswith("\r\n") and text.strip() in command["notes"], name
    assert bytes(commands["get_readings"]["value"]) == b":BLE:QMEAS?\r\n"


def test_hioki_declares_the_adapter_update_service():
    spec = load("hioki-z3210-instruments")
    dfu = next(f["dfu"] for f in spec["features"] if f["type"] == "firmware_update")
    assert dfu["mechanisms"] == ["silabs_ota"]
    assert set(dfu["services"]) < {s["uuid"] for s in spec["services"]}
    enter = characteristic(spec, "f7bf3564")["commands"][dfu["enter"]["command"]]
    assert enter["value"] == [0] and enter["advanced"]
    assert not any(e.get("command_characteristic", "").startswith("f7bf3564") for e in spec["entities"])


@pytest.mark.parametrize("stem", ["huepar-s60-bt", "uni-t-environmental-meters"])
def test_shared_services_are_not_matchers(stem):
    device = load(stem)["device"]
    assert "service_uuids" not in device["identification"]
    assert all("service_uuids" not in m["ble"] for m in device["discovery"]["methods"])
