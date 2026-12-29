# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the December 2026 tool, instrument and gateway specs.

Vectors marked "source" come from the app, manual or program each spec cites.
The others are made up to exercise the declared fields.
"""

from __future__ import annotations

import json
import math
import re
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
        order = ">" if field.get("endianness") == "big" else "<"
        raw = struct.unpack_from(order + PACK[field["type"]], data, field["offset"])[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        out[field["name"]] = field.get("values", {}).get(raw, raw * field.get("scale", 1))
    return out


def build(command: dict, **values: str | int) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for part in command["template"]:
        if isinstance(part, int):
            out += bytes([part])
        else:
            value = values[part.strip("{}")]
            out += value.encode("ascii") if isinstance(value, str) else bytes([value])
    return out


def fields(spec: dict, name: str) -> dict:
    return {f["name"]: f for f in spec["payload_formats"][name]["fields"]}


def cut(field: dict, data: bytes) -> bytes:
    return data[field["index"]:][:field["length"]]


def commands(spec: dict, prefix: str) -> dict:
    return characteristic(spec, prefix)["commands"]


# GME


def test_gme_channel_reply():
    names = [f["name"] for f in load("gme-xrs-connect")["payload_formats"]["ChannelInfo"]["fields"]]
    reply = '40,0,"Highway",1,0,0,0,0,0,0'
    got = dict(zip(names, reply.split(","), strict=True))
    assert (got["channel"], got["name"], got["scan_memory_a"], got["duplex"]) == ("40", '"Highway"', "1", "0")


def test_gme_leaves_out_what_transmits():
    details = load("gme-xrs-connect")["protocol_details"]
    listed = " ".join([*details["read_commands"], *details["control_commands"], *details["advanced_commands"]])
    for word in ("WGSD", "WGTLOC", "WGTMSG"):
        assert word not in listed
        assert word in details["left_out"]
    assert "AT&F" in details["advanced_commands"]


# CTEK


@pytest.mark.parametrize(("prefix", "data", "name", "value"), [
    ("f00a0002", "3138", "battery_voltage", 12.6),
    ("f00a0004", "1388", "output_current", 5.0),
    ("f00a0007", "ff38", "charger_temperature", -2.0),
    ("f00a0023", "00000e10", "total_charging_time", 3600),
    ("f00a0027", "0157", "charge_level", 87),
])
def test_ctek_values(prefix, data, name, value):
    char = characteristic(load("ctek-cs-one-gen2"), prefix)
    assert decode(char, bytes.fromhex(data))[name] == pytest.approx(value)


# Tohnichi


def test_tohnichi_reading():
    spec = load("tohnichi-cem3-g-bt")
    line = spec["payload_formats"]["Reading"]["example"]  # source: manual
    assert len(line) + 2 == 59
    got = {n: cut(f, line) for n, f in fields(spec, "Reading").items()}
    assert (float(got["torque"]), got["torque_unit"].strip(), int(got["angle"])) == (100.0, "nm", 90)
    assert (got["judgement"], got["date"], got["time"]) == ("OO", "18/12/31", "12:59:59")
    assert list(got.values()) == line.split(",")


@pytest.mark.parametrize(("upper", "lower", "example"), [
    ("50.00", "40.00", "limits_50_40"), ("090.0", "080.0", "limits_90_80"), ("0600.", "0500.", "limits_600_500"),
])
def test_tohnichi_limits(upper, lower, example):  # source: manual
    spec = load("tohnichi-cem3-g-bt")
    sent = build(commands(spec, "55df0003")["set_torque_limits"], upper=upper, lower=lower)
    assert sent.decode() == spec["protocol_details"]["examples"][example]


def test_tohnichi_units():
    unit = commands(load("tohnichi-cem3-g-bt"), "55df0003")["set_unit"]
    codes = dict(zip(unit["parameters"]["unit"]["labels"], unit["parameters"]["unit"]["allowed"], strict=True))
    assert build(unit, unit=codes["N·m"]) == b"AT008,06\r\n"


# RADEX


def test_radex():
    spec = load("radex-rd1212-bt")
    sent = commands(spec, "e7add780")
    assert build(sent["get_dose_rate"]).hex() == "12120102" + "00" * 10  # source: program
    assert build(sent["get_serial_number"]).hex() == "12120101" + "00" * 10
    scale = fields(spec, "DoseRate")["dose_rate"]["scale"]
    assert bytes.fromhex("12120102000c")[-1] * scale == pytest.approx(0.12)


# Casella


def casella(spec: dict, name: str, data: bytes) -> dict:
    out = {}
    for key, field in fields(spec, name).items():
        raw = int.from_bytes(cut(field, data), "little")
        out[key] = None if raw == 256 ** field["length"] - 1 else raw * field.get("scale", 1)
    return out


def test_casella_broadcast():
    spec = load("casella-dbadge2")
    head = "cd02 01234567 02 1e 05 01"
    laeq = bytes.fromhex(head + "40 5203 e803 ffff 3403 5a03 00000000 50")
    common = casella(spec, "BroadcastCommon", laeq)
    assert (common["run_hours"], common["run_minutes"], common["state"], common["battery"]) == (2, 30, 1, 80)
    assert laeq[10] & 0xC0 == 0x40
    levels = casella(spec, "BroadcastLaeq", laeq)
    assert (levels["laeq"], levels["lcpk"], levels["lzpk"]) == (pytest.approx(85.0), pytest.approx(100.0), None)
    lavg = casella(spec, "BroadcastLavg", bytes.fromhex(head + "a0 f4010000 5203 7a03 ffff 5203 50 5a 50"))
    assert (lavg["dose"], lavg["threshold"], lavg["criterion"]) == (pytest.approx(50.0), 80, 90)


def test_casella_messages():
    sent = commands(load("casella-dbadge2"), "ccaa55ee-7777-aa14-aae1-112855353cc1")
    assert build(sent["hello"], client_id="client") == b"<16(client)>"
    want = {"get_run_state": b"<19()>", "live_on": b"<15(1)>", "live_off": b"<15(0)>",
            "start_run": b"<19(1)>", "pause_run": b"<19(2)>", "stop_run": b"<19(0,0)>"}
    assert {n: build(c) for n, c in sent.items() if n != "hello"} == want
    assert not sent["stop_run"].get("advanced")


# Tanita


def tanita_message(kind: int, payload: bytes) -> bytes:
    body = struct.pack(">HH", len(payload) + 3, kind) + payload
    return body + bytes([0xFF - (sum(body) & 0xFF)])


@pytest.mark.parametrize(("name", "kind"), [
    ("disconnect", 0x0001), ("get_device_info", 0x0020), ("start_measurement", 0x2010), ("get_result_count", 0x3000),
])
def test_tanita_commands(name, kind):
    spec = load("tanita-mytanita-body-composition")
    message = tanita_message(kind, b"\0")
    assert build(commands(spec, "273e5107")[name]) == bytes([0, 0, 0, len(message)]) + message
    assert f"{kind:04x}" in spec["protocol_details"]["message_types"]


def test_tanita_result():
    tags = load("tanita-mytanita-body-composition")["protocol_details"]["result"]["tags"]
    data = bytes.fromhex("01 6a32 2694 6a33 015180 6021 1c0c 6022 00e1 6024 82 6027 ffff 602b 0226")
    got, at = {}, 1
    while at < len(data):
        tag = tags[data[at:at + 2].hex()]
        raw = data[at + 2:][:tag["length"]]
        got[tag["name"]] = None if set(raw) == {0xFF} else int.from_bytes(raw, "big") * tag.get("scale", 1)
        at += 2 + tag["length"]
    assert got["weight"] == pytest.approx(71.8)
    assert got["body_fat"] == pytest.approx(22.5)
    assert got["body_water"] == pytest.approx(55.0)
    assert got["time"] / 2 == 12 * 3600
    assert got["basal_metabolic_rate"] is None


# SKF


def test_skf_overall():
    char = characteristic(load("skf-quickcollect-cmdt-391"), "81b4a718")
    got = decode(char, struct.pack("<fffB3x", 2.5, 0.75, 41.0, 0b01))
    assert (got["velocity"], got["enveloped_acceleration"], got["temperature"]) == (2.5, 0.75, 41.0)
    assert (got["settled"], got["overload"]) == ("Yes", "No")


def test_skf_status_and_control():
    spec = load("skf-quickcollect-cmdt-391")
    got = decode(characteristic(spec, "1f48dff6"), bytes([2, 0x34, 0b010, 1]))
    assert (got["capture"], got["sample_rate_code"], got["sample_count_code"]) == ("Waveform ready", 4, 3)
    assert (got["settled"], got["overload"]) == ("Yes", "No")
    sent = commands(spec, "769f4efe")
    assert (build(sent["start_overall"]), build(sent["stop_overall"])) == (b"\x04\x01", b"\x04\x00")
    labels = sent["set_sample_rate"]["parameters"]["rate"]["labels"]
    assert build(sent["set_sample_rate"], rate=labels.index("12800")) == b"\x01\x04"


# SOLA


def test_sola_reading():
    spec = load("sola-go-smart")
    form = spec["payload_formats"]["Reading"]
    parts = "*25;101010001;12.35;-0.40".split(form["delimiter"])
    got = {f["name"]: parts[f["index"]] for f in form["fields"]}
    assert (got["start"], float(got["angle"]), float(got["relative_angle"])) == ("*25", 12.35, -0.40)
    assert 100 * math.tan(math.radians(45)) == pytest.approx(100)


def test_sola_commands():  # source: app
    sent = commands(load("sola-go-smart"), "0783b03e-8535-b5a0-7140-a304d2495cba")
    assert build(sent["unit_degrees"]) == b"*set;u;1;\n"
    assert build(sent["relative_mode"]) == b"*set;r;1;----;----;\n"
    assert build(sent["auto_power_off_off"]) == b"*set;p;2;\r\n"


@pytest.mark.parametrize(("name", "level"), [
    ("SOLA_GO", True), ("SOLA_METRON 60", False), ("SOLA_Cito", False), ("GO", False),
])
def test_sola_name(name, level):
    rule = load("sola-go-smart")["device"]["discovery"]["methods"][0]["ble"]["local_name"]
    assert bool(re.search(rule["value"], name)) is level


# Hanna


def test_hanna_reading():
    spec = load("hanna-halo2")
    parts = "M,-,5,7.01,pH,-0.5,mV,25.1,\u2103".split(",")
    got = {f["name"]: parts[f["index"]] for f in spec["payload_formats"]["Reading"]["fields"]}
    assert (float(got["ph"]), float(got["potential"]), float(got["temperature"])) == (7.01, -0.5, 25.1)
    bits = spec["protocol_details"]["status_bits"]
    assert [text for bit, text in bits.items() if int(got["status"]) & bit] == ["pH is steady", "Temperature is steady"]


def test_hanna_commands():  # source: app
    sent = commands(load("hanna-halo2"), "6e400002")
    assert (build(sent["start_readings"]), build(sent["stop_readings"])) == (b"set meas on", b"set meas off")


# BW Solo


def crc(spec: dict, data: bytes) -> int:
    rule = spec["protocol_details"]["checksum"]
    assert not rule["reflected"]
    value = rule["initial"]
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = ((value << 1) ^ rule["polynomial"] if value & 0x8000 else value << 1) & 0xFFFF
    return value ^ rule["final_xor"]


@pytest.mark.parametrize(("name", "frame"), [  # source: app
    ("open_session", "7b41000740a20101fbc07d"),
    ("get_sensor_info", "7b41000640a1013ffb7d"),
    ("get_readings", "7b41000640a001b9f87d"),
])
def test_bw_solo_requests(name, frame):
    spec = load("honeywell-bw-solo")
    sent = build(commands(spec, "3d115840")[name])
    assert sent.hex() == frame
    assert int.from_bytes(sent[2:4], "big") + 4 == len(sent)
    assert crc(spec, sent[:-3]) == int.from_bytes(sent[-3:-1], "big")


def test_bw_solo_reading():
    spec = load("honeywell-bw-solo")
    data = bytearray(18) + struct.pack(">H", 0x0201) + struct.pack("<f", 10.0) + bytes([1, 67, 0])
    data[7] = 90
    frame = b"\x7b\x41" + struct.pack(">H", len(data) + 6) + b"\x40\xa0\x01" + data
    got = {n: cut(f, frame) for n, f in fields(spec, "Readings").items()}
    details = spec["protocol_details"]
    assert details["gases"][got["sensor_type"][0]] == "H2S"
    assert struct.unpack("<f", got["value"])[0] == 10.0
    assert details["alarms"][got["alarm"][0]] == "High"
    assert (details["units"][got["unit_code"][0]], got["decimals"][0], got["battery"][0]) == ("ppm", 1, 90)


# Nix


def test_nix_scan_and_colour():
    spec = load("nix-mini-2-pro-2")
    got = decode(characteristic(spec, "bebc4002"), struct.pack("<4H", 9, 100, 300, 200))
    r, g, b = got["channel_1"], got["channel_2"], got["channel_3"]
    assert (r, g, b) == (100, 200, 300)
    formula = spec["protocol_details"]["colour"]["formula"]
    terms = [t.split()[1:] for t in formula.split(") /")[0].strip("(").split(" + ")]
    assert terms == [["r", "r"], ["r", "g"], ["r", "b"], ["r"], ["g", "g"], ["g", "b"], ["g"], ["b", "b"], ["b"], []]


@pytest.mark.parametrize(("raw", "percent"), [(100, 100), (75, 80), (64, 60), (0, 0)])
def test_nix_battery(raw, percent):
    battery = load("nix-mini-2-pro-2")["protocol_details"]["battery"]
    level = 5 * raw + 1410
    assert max((p for above, p in battery["percent_above"].items() if level > above), default=0) == percent


# Testo


@pytest.mark.parametrize(("data", "name", "value"), [  # source: both programs
    ("10801400000006a5 08000000 56656c6f63697479 dbe7763d 0200", "Velocity", 0.0603),
    ("10801700000006e1 0b000000 54656d7065726174757265 746eca41 0100", "Temperature", 25.304),
    ("108016000000071d 0c000000 426174746572794c6576656c de89be42 29e2", "BatteryLevel", 95.269),
    (None, "DifferentialPressure", 7482.0),
])
def test_testo_reading(data, name, value):
    spec = load("testo-smart-probes")
    frame = bytes.fromhex(data or spec["payload_formats"]["Reading"]["example"])
    form = fields(spec, "Reading")
    end = form["name"]["index"] + int.from_bytes(cut(form["name_length"], frame), "little")
    assert frame[form["name"]["index"]:end].decode("ascii") == name
    assert struct.unpack_from("<f", frame, end)[0] == pytest.approx(value, abs=0.001)
    assert spec["protocol_details"]["headers"][cut(form["header"], frame).hex()] == name
    assert name in spec["protocol_details"]["names"]


def test_testo_start():  # source: program
    sent = commands(load("testo-smart-probes"), "0000fff1")
    assert [build(sent[f"start_{n}"]).hex() for n in (1, 2, 3)] == [
        "5600030000000c69023e81", "200000000000077b", "110000000000035a"]


# Cassia


def test_cassia_requests():
    ends = {e["name"]: e for e in load("cassia-bluetooth-gateways")["http_endpoints"]}
    write = ends["Write"]
    path = write["path"].format(mac="CC:1B:E0:00:00:00", handle=37, hex="0100")
    assert (write["method"], path) == ("GET", "/gatt/nodes/CC:1B:E0:00:00:00/handle/37/value/0100")
    value = json.loads(ends["Read"]["response_body"]["example"])["value"]
    assert bytes.fromhex(value) == b"V1.6.1"  # source: API guide
    assert json.loads(ends["Connect"]["request_body"]["example"])["type"] == "random"
    assert ends["Restart the gateway"]["advanced"]
