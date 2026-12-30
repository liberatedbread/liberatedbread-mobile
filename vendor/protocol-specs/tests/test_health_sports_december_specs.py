# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the health and sports specs added in December 2026."""

from __future__ import annotations

import re
import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
PACK = {"uint8": "B", "int8": "b", "uint16": "H", "int16": "h", "uint32": "I"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s.get("characteristics", []) if c["uuid"].startswith(prefix))


def decode(fields: list[dict], data: bytes) -> dict:
    out = {}
    for field in fields:
        order = ">" if field.get("endianness") == "big" else "<"
        raw = struct.unpack_from(order + PACK[field["type"]], data, field["offset"])[0]
        if mask := field.get("mask"):
            raw = (raw & mask) // (mask & -mask)
        if raw in field.get("no_reading", {}).get("values", {}):
            out[field["name"]] = None
        elif "values" in field:
            out[field["name"]] = field["values"][raw]
        else:
            out[field["name"]] = raw * field.get("scale", 1)
    return out


def example(spec: dict, name: str) -> bytes:
    return bytes.fromhex(spec["payload_formats"][name]["example"])


def u16_fields(fmt: dict, data: bytes, signed: set[str]) -> dict:
    """Two-byte little-endian payload_formats fields."""
    return {
        f["name"]: int.from_bytes(data[f["index"]:f["index"] + 2], "little", signed=f["name"] in signed)
        * f.get("scale", 1)
        for f in fmt["fields"] if f.get("length") == 2
    }


def render(command: dict, **values: int) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for part in command["template"]:
        if isinstance(part, int):
            out += bytes([part])
        else:
            name = part.strip("{}")
            out += struct.pack("<" + PACK[command["parameters"][name]["type"]], values[name])
    return out


# ── A&D UA-651BLE ───────────────────────────────────────────────────────────


def test_and_published_reading():
    spec = load("and-ua-651ble")
    got = decode(characteristic(spec, "00002a35")["format"], example(spec, "BloodPressure"))
    assert (got["systolic"], got["diastolic"], got["mean_arterial_pressure"], got["pulse"]) == (125, 80, 102, 64)
    stamp = [got[k] for k in ("year", "month", "day", "hour", "minute", "second")]
    assert stamp == [2017, 1, 16, 12, 39, 54]


def test_and_failed_measurement_is_not_a_reading():
    frame = bytes.fromhex("16ff07ff07ff07e107010e162c04ff070000")
    got = decode(characteristic(load("and-ua-651ble"), "00002a35")["format"], frame)
    assert [got[k] for k in ("systolic", "diastolic", "mean_arterial_pressure", "pulse")] == [None] * 4


def test_and_clock():
    command = characteristic(load("and-ua-651ble"), "00002a08")["commands"]["set_clock"]
    got = render(command, year=2017, month=1, day=16, hour=12, minute=39, second=54)
    assert got.hex() == "e10701100c2736"


# ── greenTEG CORE ───────────────────────────────────────────────────────────


def test_core_vendor_example():
    spec = load("greenteg-core")
    got = decode(characteristic(spec, "00002101")["format"], example(spec, "CoreReading"))
    assert got["core_temperature"] == pytest.approx(38.65)
    assert got["skin_temperature"] == pytest.approx(34.20)
    assert got["heat_strain_index"] == pytest.approx(3.9)
    assert (got["quality"], got["heart_rate_state"], got["heart_rate"]) == ("Poor", "No signal", None)


def test_core_missing_temperature():
    fields = characteristic(load("greenteg-core"), "00002101")["format"]
    assert decode(fields, bytes.fromhex("00ff7f00000000300000"))["core_temperature"] is None


def test_core_broadcast():
    spec = load("greenteg-core")
    data = example(spec, "CoreBroadcast")
    assert int.from_bytes(data[:2], "little") == spec["device"]["identification"]["manufacturer_data"]["company_id"]
    got = u16_fields(spec["payload_formats"]["CoreBroadcast"], data, set())
    assert got["core_temperature"] == pytest.approx(37.299)


def test_core_heart_rate():
    commands = characteristic(load("greenteg-core"), "00002102")["commands"]
    assert render(commands["send_heart_rate"], bpm=168).hex() == "13a8"


# ── Favero Assioma ──────────────────────────────────────────────────────────


def test_assioma_power_is_signed():
    fields = characteristic(load("favero-assioma"), "00002a63")["format"]
    assert decode(fields, bytes.fromhex("2300fa00"))["power"] == 250
    assert decode(fields, bytes.fromhex("0000fbff"))["power"] == -5


def test_assioma_cadence():
    fields = {f["name"]: f for f in load("favero-assioma")["payload_formats"]["CyclingPower"]["fields"]}
    scale = fields["crank_event_time"]["scale"]
    # Two turns in 1365 ticks, with the clock wrapping.
    seconds = ((400 - 64571) % 65536) * scale
    assert 2 * 60 / seconds == pytest.approx(90, abs=0.1)


# ── OpenBCI Ganglion ────────────────────────────────────────────────────────


def ganglion_samples(data: bytes, bits: int) -> list[int]:
    stream = int.from_bytes(data, "big")
    out = []
    for i in range(8):
        value = stream >> (len(data) * 8 - bits * (i + 1)) & ((1 << bits) - 1)
        value &= ~1
        out.append(value - (1 << bits) if value >> (bits - 1) else value)
    return out


@pytest.mark.parametrize(("name", "bits", "data"), [
    # OpenBCI's own test data; the first sample of each.
    ("Samples18", 18, "0000000020002800048000bc00070028c00a"),
    ("Samples19", 19, "000000000800050000480009f001b000300008"),
])
def test_ganglion_packing(name, bits, data):
    raw = bytes.fromhex(data)
    field = next(f for f in load("openbci-ganglion")["payload_formats"][name]["fields"] if f["name"] == "samples")
    assert len(raw) == field["length"] == bits
    assert ganglion_samples(raw, bits)[:4] == [0, 2, 10, 4]


def test_ganglion_negative_sample():
    assert ganglion_samples(b"\xff" * 18, 18) == [-2] * 8


def test_ganglion_packet_ids_do_not_overlap():
    packets = load("openbci-ganglion")["protocol_details"]["packets"]
    for firmware in ("firmware_2", "firmware_3"):
        ids = [i for v in packets[firmware].values() if isinstance(v, list) for i in range(v[0], v[1] + 1)]
        assert len(ids) == len(set(ids)) and max(ids) < 201


def test_ganglion_commands_are_one_character():
    commands = characteristic(load("openbci-ganglion"), "2d30c083")["commands"]
    assert {n: render(c).decode() for n, c in commands.items()} == {
        "start_stream": "b", "stop_stream": "s", "accelerometer_on": "n", "accelerometer_off": "N",
        "impedance_start": "z", "impedance_stop": "Z", "test_signal_on": "[", "test_signal_off": "]",
        "soft_reset": "v",
    }


# ── Rapsodo MLM2PRO ─────────────────────────────────────────────────────────


def test_rapsodo_status():
    spec = load("rapsodo-mlm2pro")
    got = decode(characteristic(spec, "62030e19")["format"], example(spec, "Status"))
    assert list(got.values()) == [1, 11, 4, 1, 19, 76]


def test_rapsodo_shot():
    spec = load("rapsodo-mlm2pro")
    fmt = spec["payload_formats"]["Shot"]
    signed = {"club_speed", "ball_speed", "horizontal_launch_angle", "vertical_launch_angle", "spin_axis"}
    got = u16_fields(fmt, example(spec, "Shot"), signed)
    assert list(got.values()) == pytest.approx([6.8, 7.9, -3.0, 26.6, -5.6, 2044, 5, 10])


def test_rapsodo_settings_pressure():
    fields = {f["name"]: f for f in load("rapsodo-mlm2pro")["payload_formats"]["Settings"]["fields"]}
    assert fields["air_pressure"]["index"] == 4 and fields["air_temperature"]["index"] == 6
    # 101,325 Pa and 15 °C, from the client's own test.
    assert (struct.pack("<h", (101325 - 50000 + 0x8000) % 0x10000 - 0x8000) + struct.pack("<h", 1500)).hex() == "7dc8dc05"


# ── Shearwater ──────────────────────────────────────────────────────────────


def slip_decode(data: bytes) -> bytes:
    assert data.endswith(b"\xc0")
    return data[:-1].replace(b"\xdb\xdc", b"\xc0").replace(b"\xdb\xdd", b"\xdb")


def test_shearwater_requests():
    commands = characteristic(load("shearwater-dive-computers"), "27b7570b")["commands"]
    # Seen on air, from shearwater-rs.
    assert render(commands["read_serial_number"]).hex() == "0100ff010400228010c0"
    for command in commands.values():
        frame = render(command)
        body = slip_decode(frame[2:])
        assert frame[:2] == b"\x01\x00" and body[:2] == b"\xff\x01" and body[3] == 0
        assert body[2] == len(body) - 4 + 1
        assert body[4] == 0x22, "only reads"


def test_shearwater_model_reply():
    spec = load("shearwater-dive-computers")
    reply = example(spec, "ReadReply")
    assert reply[2] == len(reply) - 4 + 1
    assert spec["protocol_details"]["models"][reply[7]] == "Perdix 2"


# ── SOOIL Dana ──────────────────────────────────────────────────────────────


def test_dana_name_pattern():
    spec = load("sooil-dana-insulin-pumps")
    pattern = spec["device"]["discovery"]["methods"][0]["ble"]["local_name"]["value"]
    assert re.search(pattern, "XYZ00000AB")
    assert not re.search(pattern, "XYZ00000ABC")


def test_dana_stays_identify_only():
    """No command, key or entity may be added here."""
    spec = load("sooil-dana-insulin-pumps")
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["safety_advisory"]["severity"] == "danger"
    assert not {"commands", "services", "entities", "initialization", "keep_alive"} & set(spec)


# ── BACtrack ────────────────────────────────────────────────────────────────


def test_bactrack_c6_result():
    spec = load("bactrack-breathalyzers")
    char = characteristic(spec, "862bfff1")
    frame = example(spec, "C6Message")
    assert frame[char["format_match"]["offset"]] == char["format_match"]["value"]
    assert decode(char["format"], frame)["breath_alcohol"] == pytest.approx(0.080)


def test_bactrack_mobile_result():
    char = characteristic(load("bactrack-breathalyzers"), "3caa0003")
    frame = bytes.fromhex("0281050320000105e0")
    assert frame[char["format_match"]["offset"]] == char["format_match"]["value"]
    got = decode(char["format"], frame)
    assert got["breath_alcohol_mobile"] == pytest.approx(0.0800)
    assert got["use_count"] == 261


def test_bactrack_commands():
    spec = load("bactrack-breathalyzers")
    c6 = characteristic(spec, "862bfff1")["commands"]
    assert render(c6["start_test"]).hex() == "0001"
    assert render(c6["set_unit"], unit=4).hex() == "060904"
    assert render(characteristic(spec, "3caa0002")["commands"]["start_test_mobile"]).hex() == "027203e0"


# ── Zephyr ──────────────────────────────────────────────────────────────────


def zephyr_crc(payload: bytes) -> int:
    crc = 0
    for byte in payload:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8C if crc & 1 else crc >> 1
    return crc


def zephyr_check(frame: bytes, framing: dict) -> None:
    assert frame[0] == int(framing["rx_start_bytes"][0], 16)
    assert frame[framing["length_offset"]] + framing["length_adjust"] == len(frame)
    assert frame[-2] == zephyr_crc(frame[3:-2])
    assert frame[-1] == 0x03


def test_zephyr_crc_check_value():
    assert zephyr_crc(b"123456789") == 0xA1


def test_zephyr_commands():
    spec = load("zephyr-bioharness")
    for command in spec["commands"].values():
        zephyr_check(render(command), spec["bluetooth_classic"]["serial"]["framing"])
    assert render(spec["commands"]["keep_alive"]).hex() == "0223000003"


@pytest.mark.parametrize(("name", "message", "expected"), [
    ("HxmData", "hxm_data", {"battery": 88, "heart_rate": 72, "distance": 100.5, "speed": 2.5, "last_beat_time": 60000, "strides": 37}),
    ("Summary", "summary", {"year": 2026, "month": 12, "day": 28, "milliseconds_of_day": 43200000, "summary_heart_rate": 72,
                            "breathing_rate": 15.4, "skin_temperature": 33.1, "posture": -5, "activity": 0.25,
                            "peak_acceleration": 1.1, "heart_rate_confidence": 100}),
])
def test_zephyr_messages(name, message, expected):
    spec = load("zephyr-bioharness")
    serial = spec["bluetooth_classic"]["serial"]
    unsolicited = next(m for m in serial["unsolicited"] if m["name"] == message)
    frame = example(spec, name)
    zephyr_check(frame, serial["framing"])
    assert frame.startswith(bytes.fromhex(unsolicited["prefix"])) and len(frame) == unsolicited["length"]
    got = decode(unsolicited["format"], frame)
    assert {k: got[k] for k in expected} == pytest.approx(expected)
