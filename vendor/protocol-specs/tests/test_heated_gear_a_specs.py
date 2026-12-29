# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the Flexwarm, Härkila, Keis, Hotronic, Digitsole and clim8 specs."""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
PACK = {"uint8": "B", "int8": "b", "uint16": "H", "int16": "h", "uint32": "I", "float32": "f"}
STEMS = [
    "flexwarm-8k-heated-coat", "harkila-heat-control", "keis-icontrol", "hotronic-xlp-bt",
    "digitsole-warm-series", "clim8-core8-glove8", "clim8-power8",
]


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def decode(char: dict, data: bytes) -> dict:
    out = {}
    for field in char["format"]:
        order = ">" if field.get("endianness") == "big" else "<"
        raw = struct.unpack_from(order + PACK[field["type"]], data, field["offset"])[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        out[field["name"]] = field.get("values", {}).get(raw, raw * field.get("scale", 1))
    return out


def encode(command: dict, **values) -> bytes:
    """Values are what a person sees; the parameter's scale turns them into raw numbers."""
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for part in command["template"]:
        if isinstance(part, int):
            out += bytes([part])
            continue
        param, value = command["parameters"][part.strip("{}")], values[part.strip("{}")]
        if param["type"] == "bytes":
            assert param["min_length"] <= len(value) <= param["max_length"]
            out += value
            continue
        raw = round(value / param.get("scale", 1))
        assert raw in param["allowed"] if "allowed" in param else param["min"] <= raw <= param["max"]
        out += struct.pack("<" + PACK[param["type"]], raw)
    return out


def matches(char: dict, data: bytes) -> bool:
    return data[char["format_match"]["offset"]] == char["format_match"]["value"]


def test_flexwarm_targets():
    spec = load("flexwarm-8k-heated-coat")
    target = characteristic(spec, "00004502")
    assert encode(target["commands"]["set_target"], celsius=40).hex() == "280028"
    assert encode(target["commands"]["set_zone_targets"], back=37, gloves=0, chest=45).hex() == "25002d"
    assert decode(target, bytes.fromhex("25002d")) == {"back_target": 37, "gloves_target": 0, "chest_target": 45}
    assert encode(target["commands"]["stop_heating"]) == bytes(3)
    with pytest.raises(AssertionError):
        encode(target["commands"]["set_target"], celsius=65)


def test_flexwarm_temperatures_are_signed():
    current = characteristic(load("flexwarm-8k-heated-coat"), "00004501")
    assert decode(current, b"\xfb") == {"current_temperature": -5}


def test_flexwarm_zones_and_power_off():
    spec = load("flexwarm-8k-heated-coat")
    zones = characteristic(spec, "0000450a")["commands"]["set_zones"]
    assert [encode(zones, zones=z).hex() for z in zones["parameters"]["zones"]["allowed"]] == ["01", "04", "05"]
    assert encode(characteristic(spec, "0000450f")["commands"]["power_off"]).hex() == "01"
    assert encode(characteristic(spec, "0000450e")["commands"]["leave_pairing_mode"]).hex() == "01"


def test_harkila_frames():
    commands = characteristic(load("harkila-heat-control"), "226c00aa")["commands"]
    key = bytes(range(8))
    assert encode(commands["pair"], key=key).hex() == "43470101080001020304050607"
    assert encode(commands["verify"], key=key).hex() == "43470201080001020304050607"
    assert encode(commands["read_temperature"]).hex() == "4347030100"
    assert encode(commands["set_temperature"], celsius=38).hex() == "434704010126"
    assert encode(commands["turn_on"]).hex() == "434705010101"
    assert encode(commands["turn_off"]).hex() == "434705010100"


def test_harkila_dial_range():
    param = characteristic(load("harkila-heat-control"), "226c00aa")["commands"]["set_temperature"]["parameters"]["celsius"]
    assert (param["min"], param["max"]) == (30, 53)


def test_harkila_replies():
    spec = load("harkila-heat-control")
    replies = characteristic(spec, "226c00bb")
    frame = bytes.fromhex(spec["payload_formats"]["Reply"]["example"])
    assert matches(replies, frame)
    assert decode(replies, frame)["temperature"] == 38
    assert not matches(replies, bytes.fromhex("434702000101"))
    text = dict(item.split("=") for item in spec["payload_formats"]["StatusText"]["example"].split())
    assert text == {"Temp": "38", "Status": "0"}


def test_keis_levels():
    serial = characteristic(load("keis-icontrol"), "00035b03-58e6-07dd-021a-08123a000301")
    level = serial["commands"]["set_level"]["parameters"]["level"]
    pairs = zip(level["labels"], level["allowed"], strict=True)
    sent = {label: encode(serial["commands"]["set_level"], level=v) for label, v in pairs}
    assert sent == {"Off": b"0", "Low": b"2", "Medium": b"4", "High": b"6"}
    assert encode(serial["commands"]["off"]) == sent["Off"]
    assert encode(serial["commands"]["get_level"]) == b"7"
    assert encode(serial["commands"]["request_pairing"]).hex() == "a0"
    for reply, name in (("3734", "Medium"), ("37ff", "Off")):
        assert matches(serial, bytes.fromhex(reply))
        assert decode(serial, bytes.fromhex(reply))["level"] == name
    assert not matches(serial, b"\xa1")


def test_hotronic_settings_match_the_reported_state():
    spec = load("hotronic-xlp-bt")
    heat = characteristic(spec, "28f98d73")["commands"]
    state = characteristic(spec, "df12aae2")
    labels = heat["set_heat"]["parameters"]["setting"]["labels"]
    assert labels == ["Off", "Standby", "1", "1.5", "2", "2.5", "3", "4"]
    for setting, label in enumerate(labels[2:], start=2):
        sent = encode(heat["set_heat"], setting=setting)
        assert decode(state, sent) == {"state": f"Setting {label}"}
    assert decode(state, encode(heat["standby"])) == {"state": "Standby"}
    assert encode(heat["off"]) == b"\x00"
    with pytest.raises(AssertionError):
        encode(heat["set_heat"], setting=8)


def test_hotronic_storage_heats_and_is_advanced():
    spec = load("hotronic-xlp-bt")
    storage = characteristic(spec, "28f98d73")["commands"]["prepare_for_storage"]
    assert storage["advanced"]
    assert decode(characteristic(spec, "df12aae2"), encode(storage)) == {"state": "Storage"}


def test_hotronic_battery_and_lights():
    spec = load("hotronic-xlp-bt")
    assert decode(characteristic(spec, "91bc6a1f"), bytes.fromhex("00009f42")) == {"battery": 79.5}
    assert encode(characteristic(spec, "7a3b4021")["commands"]["flash_lights"]).hex() == "b1"


def test_digitsole_commands():
    commands = characteristic(load("digitsole-warm-series"), "99dd0014")["commands"]
    assert encode(commands["start_heating"], celsius=32).hex() == "3140014001"
    assert encode(commands["start_heating"], celsius=45).hex() == "31c201c201"
    assert encode(commands["set_timer"], seconds=1800).hex() == "32080701"
    fixed = {name: encode(c).hex() for name, c in commands.items() if "value" in c}
    assert fixed == {"stop": "30", "get_target": "33", "cancel_timer": "32000000", "get_timer": "34"}
    with pytest.raises(AssertionError):
        encode(commands["start_heating"], celsius=46)


def test_digitsole_readings():
    spec = load("digitsole-warm-series")
    answers = characteristic(spec, "99dd0105")
    assert matches(answers, bytes.fromhex("02054001"))
    assert decode(answers, bytes.fromhex("02054001"))["right_target"] == pytest.approx(32)
    assert not matches(answers, bytes.fromhex(spec["payload_formats"]["Answer"]["example"]))
    assert decode(characteristic(spec, "99dd0016"), bytes.fromhex("50004b00")) == {"right_battery": 80, "left_battery": 75}
    assert decode(characteristic(spec, "99dd0014"), bytes.fromhex("603101")) == {"side": "Right", "command": 0x31, "result": "Done"}


def payload(spec: dict, name: str) -> dict:
    layout = spec["payload_formats"][name]
    data, out = bytes.fromhex(layout["example"]), {}
    for field in layout["fields"]:
        raw = data[field["index"]:][:field["length"]]
        out[field["name"]] = int.from_bytes(raw, "little", signed="scale" in field) * field.get("scale", 1)
    return out


def test_clim8_first_generation():
    spec = load("clim8-core8-glove8")
    commands = characteristic(spec, "6e400002")["commands"]
    assert encode(commands["sleep"]).hex() == "d04f00"
    assert encode(commands["get_device_info"]).hex() == "c744"
    assert encode(commands["set_time"], unix_time=0x01020304).hex() == "d44404030201"
    shirt = payload(spec, "Clim8Short")
    assert (shirt["temperature_1"], shirt["temperature_2"], shirt["battery"]) == (35, 34, 80)
    glove = payload(spec, "Glove8Short")
    assert (glove["temperature"], (glove["battery"] + 600) * 10) == (35, 7800)


def test_clim8_second_generation_readings():
    spec = load("clim8-power8")
    assert decode(characteristic(spec, "835e1401"), bytes.fromhex("3002")) == {"temperature": 35}
    power = decode(characteristic(spec, "835e1402"), bytes.fromhex("401ff4010001"))
    assert power == {"voltage": pytest.approx(8), "current": 500, "powered_off": "On", "battery_low": "No", "heating": "Yes"}
    timer = decode(characteristic(spec, "835e140e"), bytes.fromhex("0403020108070700"))
    assert timer == {"start_time": 0x01020304, "duration": 1800, "timer_enabled": "On"}


def test_clim8_second_generation_mode_change():
    spec = load("clim8-power8")
    modes = characteristic(spec, "835e140c")
    record = bytes([0b01111001]) + bytes(range(32))
    assert decode(modes, record) == {"selected_mode": 1, "led_brightness": 3}
    mask = modes["format"][0]["mask"]
    changed = bytes([record[0] & ~mask | 3]) + record[1:]
    assert decode(modes, changed) == {"selected_mode": 3, "led_brightness": 3}
    assert changed[0] == 0b01111011 and changed[1:] == record[1:]
    control = characteristic(spec, "835e1405")["commands"]
    assert {name: encode(c).hex() for name, c in control.items()} == {"sleep": "f2", "wake": "f3"}


@pytest.mark.parametrize("stem", STEMS)
def test_every_heated_spec_warns_and_can_stop(stem):
    spec = load(stem)
    assert spec["device"]["safety_advisory"]["severity"] == "warning"
    commands = {n: c for s in spec["services"] for ch in s["characteristics"] for n, c in ch.get("commands", {}).items()}
    stops = [c for n, c in commands.items() if n in {"power_off", "turn_off", "off", "stop", "sleep"}]
    assert stops and not any(c.get("advanced") for c in stops)
