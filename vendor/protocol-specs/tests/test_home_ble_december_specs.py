# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the December home appliance, climate and lighting specs."""

from __future__ import annotations

import hashlib
import hmac
import math
import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
PACK = {"uint8": "B", "int8": "b", "uint16": "H", "int16": "h", "uint32": "I",
        "int32": "i", "float32": "f", "float64": "d"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def decode(fields: list[dict], data: bytes) -> dict:
    """Read the typed fields of a `format` or a payload format, skipping any past the end."""
    out = {}
    for field in fields:
        start = field.get("offset", field.get("index"))
        if field.get("type") not in PACK or start + field["length"] > len(data):
            continue
        order = ">" if field.get("endianness") == "big" else "<"
        raw = struct.unpack_from(order + PACK[field["type"]], data, start)[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        if raw in field.get("no_reading", {}).get("values", {}):
            value = None
        elif "scale" in field or "value_offset" in field:
            value = raw * field.get("scale", 1) + field.get("value_offset", 0)
        else:
            value = field.get("values", {}).get(raw, raw)
        out[field["name"]] = value
    return out


def matches(char: dict, data: bytes) -> bool:
    return data[char["format_match"]["offset"]] == char["format_match"]["value"]


def encode(command: dict, **values) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for part in command["template"]:
        if isinstance(part, int):
            out += bytes([part])
            continue
        name = part.strip("{}")
        parameter = command["parameters"][name]
        if parameter.get("auto") == "checksum":
            out += bytes([sum(out[parameter["checksum_start"]:]) & 0xFF])
        elif parameter["type"] == "bytes":
            assert parameter["min_length"] <= len(values[name]) <= parameter["max_length"]
            out += values[name]
        else:
            assert parameter["min"] <= values[name] <= parameter["max"]
            order = ">" if parameter.get("endianness") == "big" else "<"
            out += struct.pack(order + PACK[parameter["type"]], values[name])
    return out


def example(spec: dict, name: str) -> tuple[list[dict], bytes]:
    layout = spec["payload_formats"][name]
    return layout["fields"], bytes.fromhex(layout["example"])


# Honeywell HPA250B

def test_hpa250b_commands():
    commands = characteristic(load("honeywell-hpa250b"), "0000ffe9")["commands"]
    expected = {
        "power_toggle": "a501", "mode_germ": "a502", "mode_general": "a504", "mode_allergen": "a508",
        "mode_turbo": "a510", "voc_toggle": "a520", "timer_up": "a50001", "timer_down": "a50002",
        "light_cycle": "a50004", "pollen_toggle": "a50008",
    }
    fixed = {name: encode(c) for name, c in commands.items() if "value" in c}
    assert fixed == {name: bytes.fromhex(head).ljust(20, b"\0") for name, head in expected.items()}
    # Buttons combine: this frame is one of the client's own test cases.
    combined = bytearray(20)
    for name in ("light_cycle", "timer_down", "pollen_toggle", "voc_toggle"):
        combined = bytearray(a | b for a, b in zip(combined, fixed[name], strict=True))
    assert combined.hex() == "a5200e" + "00" * 17


def test_hpa250b_hello_uses_the_system_id():
    system_id = bytes.fromhex("0100530000005e00")
    address = bytes(system_id[i] for i in (7, 6, 5, 2, 1, 0))
    assert address.hex(":") == "00:5e:00:53:00:01"
    hello = characteristic(load("honeywell-hpa250b"), "0000ffe9")["commands"]["hello"]
    assert encode(hello, address=address) == b"MAC+" + address


@pytest.mark.parametrize(("frame", "expected"), [
    ("a509000000", ("on", "off", "off", "Germ", "on", "green", 0)),
    ("a521050000", ("on", "off", "off", "Allergen", "dim", "amber", 0)),
    ("a50705000a", ("on", "on", "on", "none", "dim", "amber", 10)),
    ("a5030a0012", ("on", "on", "off", "none", "off", "red", 18)),
])
def test_hpa250b_state(frame, expected):
    char = characteristic(load("honeywell-hpa250b"), "0000ffe4")
    data = bytes.fromhex(frame)
    assert matches(char, data)
    got = decode(char["format"], data)
    assert tuple(got[k] for k in ("power", "auto_voc", "pollen", "fan_mode", "panel_light", "voc_level", "timer")) == expected


def test_hpa250b_filter_life():
    fields = characteristic(load("honeywell-hpa250b"), "0000ffe4")["format"]
    got = decode(fields, bytes.fromhex("a5210600001800000000000000000000"))
    assert (got["prefilter_life"], got["hepa_life"]) == (24, None)


# NutriBullet Balance

def test_nutribullet_profiles_are_advanced_and_have_the_stated_length():
    commands = characteristic(load("nutribullet-balance"), "18470008")["commands"]
    seconds = {n: sum(c["value"][::2]) / 4 for n, c in commands.items()}
    assert seconds == {"profile_standard": 45, "profile_super": 51, "profile_crush": 31, "profile_pulse": 17}
    assert bytes(commands["profile_super"]["value"]).hex() == "28a00c0028a00c0064a0"
    assert all(c["advanced"] and len(c["value"]) % 2 == 0 for c in commands.values())


def test_nutribullet_offers_no_control_that_runs_the_motor():
    assert all(e["platform"] == "sensor" and "commands" not in e for e in load("nutribullet-balance")["entities"])


def test_nutribullet_empty_scale_is_negative():
    fields = characteristic(load("nutribullet-balance"), "1bc50002")["format"]
    assert decode(fields, bytes.fromhex("9cffffff"))["weight_raw"] == -100


# Air Mentor Pro

def test_air_mentor_climate():
    spec = load("air-mentor-pro")
    fields, data = example(spec, "ClimateBroadcast")
    got = decode(fields, data)
    assert (got["tvoc"], got["sensor_humidity"], got["air_quality_index"]) == (185, 45, 325)
    case = got["sensor_temperature"]
    room = case - got["temperature_correction"]
    assert (case, room) == (pytest.approx(24.99), pytest.approx(19.89))
    assert int.from_bytes(data[:2], "little") == spec["device"]["identification"]["manufacturer_data"]["company_id"]

    def e(t):
        return math.exp(17.62 * t / (t + 243.12))
    assert got["sensor_humidity"] * e(case) / e(room) == pytest.approx(61.3, abs=0.2)


def test_air_mentor_particles():
    spec = load("air-mentor-pro")
    fields, data = example(spec, "ParticleBroadcast")
    got = decode(fields, data)
    assert (got["co2"], got["pm2_5"], got["pm10"]) == (10000, 3, 3)
    ids = spec["device"]["identification"]["manufacturer_data"]["additional_company_ids"]
    assert int.from_bytes(data[:2], "little") in ids


# Oregon Scientific Weather@Home

def test_oregon_current_readings():
    char = characteristic(load("oregon-weather-at-home"), "74e78e10")
    data = bytes.fromhex("01fb002201ff7fff7f7f7f7f7fffff7f7f7f7f7f")
    assert matches(char, data)
    got = decode(char["format"], data)
    assert got["indoor_temperature"] == pytest.approx(25.1)
    assert got["sensor_1_temperature"] == pytest.approx(29.0)
    assert got["sensor_2_temperature"] is None and got["indoor_humidity"] is None
    # The fields cover the whole message once.
    covered = [b for f in char["format"] for b in range(f["offset"], f["offset"] + f["length"])]
    assert covered == list(range(20))


def test_oregon_highs_and_lows():
    spec = load("oregon-weather-at-home")
    fields, data = example(spec, "HighsAndLows")
    assert not matches(characteristic(spec, "74e78e10"), data)
    got = decode(fields, data)
    names = ("indoor_temperature_high", "indoor_temperature_low", "sensor_1_temperature_high", "sensor_1_temperature_low")
    assert [got[n] for n in names] == pytest.approx([25.1, 22.7, 29.0, 18.2])


def test_oregon_history():
    spec = load("oregon-weather-at-home")
    fields, data = example(spec, "HourlyHistory")
    samples = [decode([{**f, "index": f["index"] + 3 * n} for f in fields if f["name"] in ("temperature", "humidity")], data)
               for n in range(5)]
    assert [s["temperature"] for s in samples] == pytest.approx([12.8, 12.3, 11.8, 11.4, 11.1])
    assert [s["humidity"] for s in samples] == [64, 64, 65, 66, 69]
    commands = characteristic(spec, "74e78e03")["commands"]
    assert encode(commands["get_history_indoor"]).hex() == "8100ff"
    assert encode(commands["get_history_sensor"], sensor=data[0]).hex() == "8110ff"


# Grundfos ALPHA3

def geni_crc(data: bytes) -> bytes:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (crc << 1 ^ (0x1021 if crc & 0x8000 else 0)) & 0xFFFF
    return (crc ^ 0xFFFF).to_bytes(2, "big")


def test_grundfos_requests_are_well_formed():
    commands = characteristic(load("grundfos-alpha3"), "859cffd1")["commands"]
    for name, command in commands.items():
        frame = encode(command)
        assert frame[1] + 4 == len(frame), name
        assert geni_crc(frame[1:-2]) == frame[-2:], name
        assert name.startswith("read_")


@pytest.mark.parametrize("name", ["FlowHead", "Motor", "Energy", "Mode"])
def test_grundfos_captured_replies_check_out(name):
    _, data = example(load("grundfos-alpha3"), name)
    assert data[1] + 4 == len(data)
    assert geni_crc(data[1:-2]) == data[-2:]


def test_grundfos_readings():
    spec = load("grundfos-alpha3")
    flow = decode(*example(spec, "FlowHead"))
    assert flow["flow"] == pytest.approx(0.723, abs=0.001)
    assert flow["head"] == pytest.approx(1.834, abs=0.001)
    motor = decode(*example(spec, "Motor"))
    assert motor["mains_voltage"] == pytest.approx(215.5, abs=0.1)
    assert motor["motor_current"] == pytest.approx(0.039, abs=0.001)
    assert motor["power"] == pytest.approx(7.55, abs=0.01)
    assert motor["motor_speed"] == pytest.approx(2928, abs=1)
    assert decode(*example(spec, "Energy"))["energy"] == pytest.approx(378.978, abs=0.001)
    counters = decode(*example(spec, "Counters"))
    assert (counters["start_count"], counters["running_time"]) == (41, 0x7C46A)
    assert decode(*example(spec, "Mode"))["control_mode"] == 0


# Logitech POP

def test_pop_counter_and_battery_do_not_overlap():
    fields = {f["name"]: f for f in load("logitech-pop-switch")["payload_formats"]["PressBroadcast"]["fields"]}
    assert (fields["press_counter"]["index"], fields["battery_voltage"]["index"]) == (5, 9)
    end = 0
    for field in fields.values():
        assert field["index"] == end
        end += field["length"]
    assert end == 11


# Duravit SensoWash Starck f

def test_sensowash_frames():
    commands = characteristic(load("duravit-sensowash-starck-f"), "00013333")["commands"]
    assert encode(commands["stop"]).hex() == "5505030104"
    assert encode(commands["flush_eco"]).hex() == "5505030c0f"
    assert encode(commands["flush_full"]).hex() == "5505030b0e"
    assert not commands["stop"].get("advanced")
    for name, command in commands.items():
        values = {k: p["max"] for k, p in command.get("parameters", {}).items() if "auto" not in p}
        frame = encode(command, **values)
        assert frame[:2].hex() == "5505" and frame[2] == len(frame) - 2, name
        assert frame[-1] == sum(frame[2:-1]) & 0xFF, name


def test_sensowash_state():
    char = characteristic(load("duravit-sensowash-starck-f"), "00012222")
    frame = bytes.fromhex("550504531467")
    assert matches(char, frame)
    got = decode(char["format"], frame)
    assert (got["seated"], got["dryer_running"]) == ("yes", "yes")


# Geberit AquaClean

def aquaclean_crc(body: bytes) -> bytes:
    crc = 0x1234
    for byte in body:
        crc = (crc << 8 | crc >> 8) & 0xFFFF
        crc ^= byte
        crc ^= (crc & 0xFF) >> 4
        crc ^= crc << 12 & 0xFFFF
        crc ^= (crc & 0xFF) << 5
    return crc.to_bytes(2, "big")


def aquaclean_frames(body: bytes) -> list[str]:
    message = b"\x04\xff" + len(body).to_bytes(2, "big") + aquaclean_crc(body) + body
    parts = [message[i:i + 19] for i in range(0, len(message), 19)]
    heads = [0x11 + 2 * (len(parts) - 1)] + [0x10 + 2 * i for i in range(1, len(parts))]
    return [(bytes([h]) + p).ljust(20, b"\0").hex(" ") for h, p in zip(heads, parts, strict=True)]


def test_aquaclean_source_vectors():
    details = load("geberit-aquaclean")["protocol_details"]
    assert aquaclean_frames(bytes.fromhex("010111050401030405")) == [details["change_report_example"]]
    state = bytes.fromhex("01010d0d08") + bytes(range(8)) + bytes(4)
    assert aquaclean_frames(state) == details["state_request"]["frames"]


def test_aquaclean_commands():
    commands = characteristic(load("geberit-aquaclean"), "3334429d-90f3-4c41-a02d-5cb3a13e")["commands"]
    numbers = {"toggle_rear_shower": 0, "toggle_lady_shower": 1, "toggle_dryer": 2, "stop": 3,
               "toggle_lid": 10, "toggle_odour_extraction": 12}
    assert {n: [encode(c).hex(" ")] for n, c in commands.items()} == {
        n: aquaclean_frames(bytes([1, 1, 9, 1, k])) for n, k in numbers.items()}
    assert not commands["stop"].get("advanced")


# OOLER

def test_ooler_commands():
    spec = load("ooler-sleep-system")
    power = characteristic(spec, "7a2623ff")["commands"]
    assert (encode(power["turn_off"]), encode(power["turn_on"])) == (b"\0", b"\1")
    assert not power["turn_off"].get("advanced")
    assert encode(characteristic(spec, "cafe2421")["commands"]["set_mode"], mode=2) == b"\2"
    temperature = characteristic(spec, "6aa46711")["commands"]["set_temperature"]
    assert encode(temperature, temperature=68) == b"\x44"
    for refused in (54, 116, 120):
        with pytest.raises(AssertionError):
            encode(temperature, temperature=refused)


def test_ooler_schedule_example():
    # The start of a schedule recorded by the client's author: off at 06:00, 68 F at 22:00.
    text = load("ooler-sleep-system")["protocol_details"]["schedule_example"]
    times, temperatures = bytes.fromhex("68012805"), bytes.fromhex("0044")
    assert times.hex(" ") in text and temperatures.hex(" ") in text
    assert struct.unpack("<2H", times) == (6 * 60, 22 * 60)
    assert list(temperatures) == [0, 68]


# Eaton HALO Home

def test_halo_bodies():
    commands = characteristic(load("eaton-halo-home"), "c4edc000-9daf-11e3-8003")["commands"]
    assert encode(commands["set_brightness"], device=32896, group=0, level=200).hex() == "808073000a000000c800000000"
    assert encode(commands["set_brightness"], device=0, group=256, level=128).hex() == "000073000a0100008000000000"
    assert encode(commands["set_color_temperature"], device=32896, group=0, kelvin=4000).hex() == "80807300" "1d000000010fa00000"
    for level, name in ((0, "turn_off"), (255, "turn_on")):
        same = encode(commands["set_brightness"], device=32896, group=0, level=level)
        assert encode(commands[name], device=32896, group=0) == same
    assert encode(commands["read_brightness"])[:5].hex() == "000073010a"


def test_halo_replies():
    spec = load("eaton-halo-home")
    assert decode(*example(spec, "BrightnessReply"))["brightness"] == 100
    fields = spec["payload_formats"]["ColorTemperatureReply"]["fields"]
    assert decode(fields, bytes.fromhex("808073001d00010fa0"))["color_temperature"] == 4000


def test_halo_packet_without_the_cipher():
    """AES is not in the standard library, so this checks the key, signature and split."""
    details = load("eaton-halo-home")["protocol_details"]
    assert "00 4d 43 50" in details["key"]
    key = hashlib.sha256(b"correct horse battery staple" + bytes.fromhex("004d4350")).digest()[::-1][:16]
    head = (0x123456).to_bytes(3, "little") + (0x8000).to_bytes(2, "little")
    body = bytes(13)
    signature = hmac.new(key, bytes(8) + head + body, hashlib.sha256).digest()[::-1][:8]
    packet = head + body + signature + b"\xff"
    assert (len(key), packet[:5].hex(), len(packet)) == (16, "5634120080", 27)
    assert (len(packet[:20]), len(packet[20:])) == (20, 7)
