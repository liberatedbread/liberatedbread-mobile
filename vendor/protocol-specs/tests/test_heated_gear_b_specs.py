# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for nine heated clothing specs.

Expected frames come from the vendors' apps, not from the specs.
"""

from __future__ import annotations

import re
import struct
from functools import reduce
from operator import xor
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
STEMS = [
    "thermacell-heated-insoles", "quanta-vici-heated-gear", "heatlover-heated-gear", "warmft-heated-gear",
    "savior-heat", "macna-heated-gear", "furygan-heat-system", "dr-warm-heated-gear", "thermrup-smart-heat",
]
PACK = {"uint8": "B", "int16": "h", "uint16": "H", "uint32": "I"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def commands(spec: dict) -> dict:
    return {n: c for s in spec["services"] for ch in s["characteristics"] for n, c in ch.get("commands", {}).items()}


def encode(command: dict, **values) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for part in command["template"]:
        if isinstance(part, int):
            out += bytes([part])
            continue
        name = part.strip("{}")
        param = command["parameters"][name]
        if param.get("auto") == "xor_checksum":
            out += bytes([reduce(xor, out[param["checksum_start"]:])])
            continue
        if param.get("auto") == "sequence":
            out += bytes([values.get(name, 0)])
            continue
        value = values.get(name, param.get("default"))
        if isinstance(value, bytes):
            assert param["min_length"] <= len(value) <= param["max_length"]
            out += value
            continue
        if "allowed" in param:
            assert value in param["allowed"]
        else:
            assert param["min"] <= value <= param["max"], f"{name}={value} is out of range"
        order = ">" if param.get("endianness") == "big" else "<"
        out += struct.pack(order + PACK[param["type"]], value)
    return out


def decode(char: dict, data: bytes) -> dict:
    if match := char.get("format_match"):
        assert data[match["offset"]] == match["value"]
    out = {}
    for field in char["format"]:
        order = ">" if field.get("endianness") == "big" else "<"
        raw = struct.unpack_from(order + PACK[field["type"]], data, field["offset"])[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        value = field.get("values", {}).get(raw, raw)
        out[field["name"]] = value if isinstance(value, str) else raw * field.get("scale", 1)
    return out


@pytest.mark.parametrize("stem", STEMS)
def test_off_is_an_ordinary_button_that_needs_no_input(stem):
    spec = load(stem)
    pressed = {e["commands"]["press"] for e in spec["entities"] if e["platform"] == "button"}
    offs = {n: c for n, c in commands(spec).items() if n.startswith("heat_off")}
    assert offs
    for name, command in offs.items():
        assert name in pressed
        assert not command.get("advanced")
        assert all(p.get("auto") for p in command.get("parameters", {}).values())
    assert spec["device"]["safety_advisory"]["severity"] == "warning"


@pytest.mark.parametrize("stem,name,hit", [
    ("quanta-vici-heated-gear", "xx QV-01", True),
    ("heatlover-heated-gear", "JD-V38_BLE0001", True),
    ("warmft-heated-gear", "vm-00-xxxx", True),
    ("warmft-heated-gear", "VY-04-xxxx", True),
    ("warmft-heated-gear", "vx-00-xxxx", False),
    ("savior-heat", "SNOW DEER 1", True),
    ("macna-heated-gear", "SAVIOR 1", False),
    ("dr-warm-heated-gear", "Dr.warm Insole_L", True),
    ("dr-warm-heated-gear", "Drawarm", False),
    ("thermrup-smart-heat", "Thermrup Duo", True),
])
def test_names(stem, name, hit):
    method = load(stem)["device"]["discovery"]["methods"][0]
    assert bool(re.search(method["ble"]["local_name"]["value"], name)) is hit


def test_thermacell():
    spec = load("thermacell-heated-insoles")
    cmds = commands(spec)
    for tail in ("", "_pack"):
        assert encode(cmds[f"heat_off{tail}"]) == b"\x00"
        assert encode(cmds[f"send_default_pin{tail}"]) == b"0000"
        assert encode(cmds[f"send_pin{tail}"], pin=b"1234") == b"1234"
        assert [encode(cmds[f"set_heat_level{tail}"], level=v)[0] for v in (0, 5, 8, 12)] == [0, 5, 8, 12]
        with pytest.raises(AssertionError):
            encode(cmds[f"set_heat_level{tail}"], level=6)
        assert cmds[f"factory_reset{tail}"]["advanced"] and cmds[f"send_pin{tail}"]["advanced"]
    # The app computes ((b ^ 5) & 2) != 0, which is bit 1 of b.
    charge = characteristic(spec, "000000b0")
    for raw in range(8):
        assert (decode(charge, bytes([raw]))["charging"] == "Charging") is (((raw ^ 5) & 2) != 0)
    assert decode(characteristic(spec, "00000030"), b"\x0c") == {"heat_level": "High"}
    example = bytes.fromhex(spec["payload_formats"]["Broadcast"]["example"])
    assert (chr(example[0]), example[1], example[2:].decode()) == ("1", 5, "Left")


def test_quanta_vici():
    spec = load("quanta-vici-heated-gear")
    cmds = commands(spec)
    assert encode(cmds["heat_off_temperature_mode"]) == bytes([20])
    assert encode(cmds["heat_off_level_mode"]) == b"\x00"
    assert encode(cmds["set_target_temperature"], temperature=40) == b"\x28"
    with pytest.raises(AssertionError):
        encode(cmds["set_target_temperature"], temperature=56)
    assert decode(characteristic(spec, "ecab0426"), bytes.fromhex("9cff"))["temperature"] == pytest.approx(-1.0)
    assert decode(characteristic(spec, "ecab0426"), bytes.fromhex("740e"))["temperature"] == pytest.approx(37.0)
    assert decode(characteristic(spec, "ecab0423"), bytes.fromhex("e402"))["battery_voltage"] == pytest.approx(7.4)
    assert decode(characteristic(spec, "ecab0424"), b"\x06")["charge_state"] == "Fully charged"


def heatlover(body: list[int]) -> bytes:
    """The app's frame: the checksum covers everything after it."""
    return bytes([0x6A, -sum(body) & 0xFF, *body, 0x97])


def test_heatlover_frames():
    spec = load("heatlover-heated-gear")
    cmds = commands(spec)
    want = {
        "heat_off": [0, 2], "heat_on": [0, 1], "get_status": [0, 0x12], "get_info": [0, 0x11],
        "get_settings": [0, 0x13], "motion_detection_off": [0, 0x23, 0], "motion_detection_on": [0, 0x23, 1],
        "start_pairing": [0, 0x40, 1], "confirm_pairing": [0, 0x40, 0],
    }
    for name in cmds:
        if name.startswith("set_temperature_"):
            t = int(name.rsplit("_", 1)[1])
            assert 38 <= t <= 55
            want[name] = [0, 0x20, 3 if t < 45 else 4 if t < 51 else 5, t, t, t]
    assert {n: encode(c) for n, c in cmds.items()} == {n: heatlover(b) for n, b in want.items()}
    vectors = spec["protocol_details"]["vectors"]
    named = {"heat_off": "off", "heat_on": "on", "get_status": "status", "set_temperature_40": "set_40_c"}
    for name, key in named.items():
        assert encode(cmds[name]).hex(" ") == vectors[key]


def test_heatlover_status():
    char = characteristic(load("heatlover-heated-gear"), "0000ae02")
    got = decode(char, heatlover([0, 0x12, 3, 74, 1, 40, 31, 1, 40, 32, 1, 40, 33, 0, 10, 1, 4, 1]))
    assert [got[f"heater_{i}_temperature"] for i in (1, 2, 3)] == [31, 32, 33]
    assert (got["mode"], got["heater_2_target"], got["walking_time"], got["running_time"]) == (3, 40, 10, 260)


def test_warmft():
    spec = load("warmft-heated-gear")
    cmds = commands(spec)
    assert encode(cmds["get_status"]).hex() == "550100aa"
    assert encode(cmds["set_heat"], temperature=50, duration=30).hex(" ") == "55 01 05 00 32 01 1e 00 00 aa"
    assert encode(cmds["heat_off"]).hex(" ") == "55 01 05 00 32 00 00 00 00 aa"
    dual = encode(cmds["set_heat_dual"], temperature_a=55, temperature_b=60, duration=15)
    assert dual.hex(" ") == "55 01 06 00 37 3c 01 0f 00 00 aa 00"
    assert len(encode(cmds["heat_off_dual"])) == len(dual) == 12
    with pytest.raises(AssertionError):
        encode(cmds["set_heat"], temperature=66)
    got = decode(characteristic(spec, "00007201"), bytes.fromhex("5501050032010f281e0000aa"))
    assert (got["temperature"], got["heating"], got["battery_raw"], got["duration"]) == (50, "On", 3880, 30)


@pytest.mark.parametrize("stem,name,values,body", [
    ("savior-heat", "power_off", {}, "aa5501020600"),
    ("savior-heat", "heat_off", {}, "aa550103030200"),
    ("savior-heat", "set_heat_level", {"level": 1}, "aa550103030201"),
    ("savior-heat", "set_temperature", {"temperature": 45}, "aa55010304012d"),
    ("savior-heat", "set_timer", {"seconds": 1800}, "aa550103050708"),
    ("macna-heated-gear", "heat_off", {}, "aa5501020300"),
    ("macna-heated-gear", "power_off", {}, "aa5501020500"),
    ("macna-heated-gear", "power_on", {}, "aa5501020600"),
    ("macna-heated-gear", "get_status", {}, "aa5501020201"),
    ("macna-heated-gear", "set_heat_level", {"level": 4}, "aa5501020304"),
    ("macna-heated-gear", "set_timer", {"seconds": 1800}, "aa550103040708"),
])
def test_savior_and_macna_commands(stem, name, values, body):
    raw = bytes.fromhex(body)
    assert encode(commands(load(stem))[name], **values) == raw + bytes([reduce(xor, raw)])


def test_savior_and_macna_vectors_and_status():
    savior, macna = load("savior-heat"), load("macna-heated-gear")
    vectors = savior["protocol_details"]["vectors"]
    assert encode(commands(savior)["power_off"]).hex(" ") == vectors["power_off"]
    assert encode(commands(savior)["set_heat_level"], level=1).hex(" ") == vectors["level_low"]
    for name, frame in macna["protocol_details"]["vectors"].items():
        assert encode(commands(macna)[name]).hex(" ") == frame
    # One frame, opposite meanings.
    assert encode(commands(savior)["power_off"]) == encode(commands(macna)["power_on"])
    assert decode(characteristic(savior, "0000ae02"), bytes.fromhex("aa5501090201025001070800320000")) == {
        "has_sensor": "Yes", "mode": "Level", "battery_percent": 80, "heat_level": "Low",
        "time_left": 1800, "target_temperature": 50,
    }
    assert decode(characteristic(macna, "0000ae02"), bytes.fromhex("aa5501050250020708")) == {
        "battery_percent": 80, "heat_level": "60%", "time_left": 1800,
    }


def test_furygan_opening():
    spec = load("furygan-heat-system")
    details = spec["protocol_details"]
    serial = bytes.fromhex(details["token_vector"]["serial"])
    pairs = [(0, 2), (1, 4), (2, 0), (3, 7), (4, 6), (5, 1), (6, 3), (7, 2),
             (0, 1), (1, 5), (2, 2), (3, 4), (0, 4), (5, 7), (6, 3), (7, 5)]
    token = bytes(serial[a] ^ serial[b] for a, b in pairs)
    assert token == bytes.fromhex(details["token_vector"]["token"])
    text = details["token"].split("The token is ")[1].split(", where")[0]
    assert token == bytes(0 if p == "00" else serial[int(p[1])] ^ serial[int(p[4])] for p in text.split(", "))
    unlock = encode(commands(spec)["unlock"], packet_id=0, token=token, pairing_id=b"\x12\x34")
    assert len(unlock) == 20 and unlock[:2] == b"\x00\x00"
    match = spec["device"]["discovery"]["methods"][0]["ble"]["manufacturer_data"]
    assert match["company_id"] == int.from_bytes(bytes.fromhex("07e1"), "little")
    payload, pattern, mask = (bytes.fromhex(x) for x in ("01030036", match["pattern"], match["mask"]))
    assert all(p & m == q & m for p, q, m in zip(payload, pattern, mask, strict=True))


def test_furygan_messages():
    spec = load("furygan-heat-system")
    cmds = commands(spec)
    assert encode(cmds["heat_off"], packet_id=3).hex() == "033000"
    assert encode(cmds["set_heat_level"], packet_id=4, level=2).hex() == "043002"
    assert encode(cmds["register_ack"], packet_id=1).hex() == "0102"
    assert encode(cmds["unpair"], packet_id=9).hex() == "0916deadcafe"
    assert encode(cmds["preheat"], packet_id=5, delay=3600000).hex(" ") == "05 39 04 00 04 93 e0 00 36 ee 80"
    assert encode(cmds["cancel_preheat"], packet_id=6) == bytes([6, 0x39]) + bytes(9)
    got = decode(characteristic(spec, "d973f2e2"), bytes.fromhex("0735010219324b01"))
    assert got == {"side": "Right", "heat_level": "Medium", "low_power": 25, "medium_power": 50,
                   "high_power": 75, "twin_mode": "On"}


def test_dr_warm():
    spec = load("dr-warm-heated-gear")
    cmds = commands(spec)
    assert encode(cmds["heat_off"]).hex() == "184800e7"
    assert encode(cmds["set_temperature_insole"], temperature=40).hex() == "184128e7"
    assert cmds["set_temperature_full_range"]["advanced"]
    with pytest.raises(AssertionError):
        encode(cmds["set_temperature"], temperature=60)
    assert decode(characteristic(spec, "0000fff7"), bytes.fromhex("184128e7")) == {"target_temperature": 40}
    status = characteristic(spec, "0000fff6")
    assert decode(status, bytes.fromhex("af040224")) == {
        "mode": "Set by app", "level": "Medium", "temperature": 36, "below_zero": "No"}
    # The app reads a set top bit as minus the other seven.
    cold = decode(status, bytes.fromhex("af040185"))
    assert (cold["temperature"], cold["below_zero"]) == (5, "Yes")


def test_thermrup():
    spec = load("thermrup-smart-heat")
    cmds = commands(spec)
    assert encode(cmds["heat_on"]).hex() == "ab2701c9"
    assert encode(cmds["heat_off"]).hex() == "ab2700c9"
    assert encode(cmds["get_status"]).hex() == "ab1000c9"
    assert encode(cmds["set_temperature"], temperature=45).hex() == "ab242dc9"
    got = decode(characteristic(spec, "0000ae04"), bytes.fromhex("ab100000002d010003c9"))
    assert got == {"temperature": 45, "power": "On", "battery_step": 3}
