# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the December 2026 media, toy and maker specs."""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
PACK = {"uint8": "B", "uint16": "H", "uint32": "I", "int8": "b", "int16": "h", "int32": "i", "float32": "f"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def decode(fields: list, data: bytes) -> dict:
    out = {}
    for field in fields:
        if field["type"] == "string":
            raw = data[field["offset"]:][:field["length"]].decode("ascii")
        else:
            order = ">" if field.get("endianness") == "big" else "<"
            raw = struct.unpack_from(order + PACK[field["type"]], data, field["offset"])[0]
        if "scale" in field:
            raw = raw * field["scale"] + field.get("value_offset", 0)
        out[field["name"]] = field.get("values", {}).get(raw, raw)
    return out


def encode(command: dict, **values) -> bytes:
    out = b""
    for part in command.get("template", command.get("value")):
        if isinstance(part, int):
            out += bytes([part])
            continue
        name = part.strip("{}")
        param = command["parameters"][name]
        value = values[name]
        if param["type"] == "bytes":
            assert param["min_length"] <= len(value) <= param["max_length"]
            out += value
        else:
            assert value in param["allowed"] if "allowed" in param else param["min"] <= value <= param["max"]
            out += struct.pack("<" + PACK[param["type"]], value)
    return out


def reflected_crc(data: bytes, poly: int) -> int:
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = crc >> 1 ^ poly if crc & 1 else crc >> 1
    return crc


# Shokz


def u32(frame: bytes, offset: int) -> int:
    return int.from_bytes(frame[offset:offset + 4], "little")


def test_shokz_firmware_request_is_gadgetbridges_vector():
    spec = load("shokz-headphones")
    want = (
        "a55a2c000100000028005ab7010000002000000002000000040000000200000003000000"
        "04000000020000000400000000000000"
    )
    assert bytes(spec["commands"]["request_firmware"]["value"]).hex() == want
    assert bytes.fromhex(spec["payload_formats"]["Frame"]["example"]).hex() == want


@pytest.mark.parametrize("name, group, code, data", [
    ("request_battery", 2, 0x03, ""), ("request_equalizer", 2, 0x08, ""), ("request_volume", 2, 0x07, ""),
    ("request_playback", 2, 0x05, ""), ("play", 1, 0x03, ""), ("pause", 1, 0x04, ""),
    ("previous_track", 1, 0x07, ""), ("next_track", 1, 0x08, ""),
    ("equalizer_standard", 1, 0x0E, "0100000000000000"), ("equalizer_vocal", 1, 0x0E, "02fc000302020000"),
    ("equalizer_bass", 1, 0x0E, "0300000000000000"), ("equalizer_treble", 1, 0x0E, "0400000000000000"),
])
def test_shokz_frames(name, group, code, data):
    spec = load("shokz-headphones")
    frame = bytes(spec["commands"][name]["value"])
    at = {f["name"]: f["index"] for f in spec["payload_formats"]["Frame"]["fields"]}
    assert (u32(frame, at["group"]), u32(frame, at["code"])) == (group, code)
    assert frame[at["data"]:].hex() == data
    assert u32(frame, at["data_length"]) == len(frame) - at["data"]
    framing = spec["bluetooth_classic"]["serial"]["framing"]
    assert int.from_bytes(frame[framing["length_offset"]:][:2], "little") + framing["length_adjust"] == len(frame)
    assert int.from_bytes(frame[8:10], "little") == len(frame) - 12
    assert u32(frame, at["rest_length"]) == len(frame) - 20
    assert int.from_bytes(frame[10:12], "little") == reflected_crc(frame[12:], 0xA001) ^ 0xFFFF


def test_shokz_battery():
    reply = bytes(28) + struct.pack("<6I", 2, 3, 4, 0x8003, 4, 2) + b"\x00\x06"
    got = decode(load("shokz-headphones")["commands"]["request_battery"]["response"]["format"], reply)
    assert got == {"group": 2, "code": 0x8003, "battery": 70}


# Godox


def test_godox_checksums():
    details = load("godox-ul60bi-lite")["protocol_details"]
    messages = [*details["messages"].values(), *(s["bytes"] for s in details["samples"]["values"])]
    assert len(messages) == 8
    for message in map(bytes.fromhex, messages):
        assert len(message) == 8
        assert reflected_crc(message[:7], 0x8C) == message[7]


def test_godox_captured_values():
    spec = load("godox-ul60bi-lite")
    fields = {f["name"]: f for f in spec["payload_formats"]["VendorMessage"]["fields"]}
    for sample in spec["protocol_details"]["samples"]["values"]:
        message = bytes.fromhex(sample["bytes"])
        kelvin = fields["colour_temperature"]
        assert message[kelvin["index"]] * kelvin["scale"] == sample["kelvin"]
        assert message[fields["brightness"]["index"]] == sample["brightness"]


def test_godox_opcode_holds_the_company():
    details = load("godox-ul60bi-lite")["protocol_details"]
    opcode = bytes.fromhex(details["opcode"]["on_air"])
    assert opcode[0] >> 6 == 3
    assert int.from_bytes(opcode[1:], "little") == details["vendor_model"]["company_id"]


# SpeedyBee


def test_speedybee_unlock_lengths():
    spec = load("speedybee-flight-controllers")
    unlock = characteristic(spec, "0000abf3")["commands"]
    assert bytes(unlock["unlock_start"]["value"]).hex() == "02000803"
    assert bytes(unlock["request_session"]["value"]).hex() == "0200082d"
    for command in unlock.values():
        assert int.from_bytes(command["value"][:2], "little") == len(command["value"]) - 2
    # Replies from the bridge's capture.
    for reply in ("0300020803", "07000608031002" + "1a00", "0500040804" + "1a00"):
        data = bytes.fromhex(reply)
        assert int.from_bytes(data[:2], "little") == len(data) - 2
        assert data[2] == len(data) - 3


def test_speedybee_msp_requests():
    commands = characteristic(load("speedybee-flight-controllers"), "0000abf1")["commands"]
    for name, message in (("request_variant", 2), ("request_battery", 110)):
        value = commands[name]["value"]
        assert bytes(value[:3]) == b"$M<"
        assert value[3:] == [0, message, message]


def test_speedybee_sends_nothing_that_moves():
    names = {n for s in load("speedybee-flight-controllers")["services"] for c in s["characteristics"] for n in c.get("commands", {})}
    assert names == {"unlock_start", "request_session", "request_variant", "request_battery"}


# micro:bit


def test_microbit_readings():
    spec = load("bbc-microbit")
    got = decode(characteristic(spec, "e95dca4b")["format"], struct.pack("<3h", 0, -512, 1024))
    assert got == {"x": 0, "y": pytest.approx(-0.512), "z": pytest.approx(1.024)}
    assert decode(characteristic(spec, "e95d9250")["format"], b"\xfb") == {"temperature": -5}
    assert decode(characteristic(spec, "e95dda90")["format"], b"\x02") == {"button_a": "long press"}


def test_microbit_uart_is_the_other_way_round():
    spec = load("bbc-microbit")
    assert characteristic(spec, "6e400002")["properties"] == ["indicate"]
    assert "write" in characteristic(spec, "6e400003")["properties"]


def test_microbit_display():
    commands = characteristic(load("bbc-microbit"), "e95d7b77")["commands"]
    rows = [f"{row:05b}".replace("0", ".").replace("1", "#") for row in commands["show_heart"]["value"]]
    assert rows == [".#.#.", "#####", "#####", ".###.", "..#.."]
    assert encode(commands["set_leds"], rows=bytes([16, 8, 4, 2, 1])).hex() == "1008040201"
    event = characteristic(load("bbc-microbit"), "e95d5404")["commands"]["send_event"]
    assert encode(event, event_type=0x1234, event_value=1).hex() == "34120100"


# Thingy:52


def test_thingy_climate():
    spec = load("nordic-thingy52")
    got = decode(characteristic(spec, "ef680201")["format"], bytes([23, 45]))
    assert sum(got.values()) == pytest.approx(23.45)
    got = decode(characteristic(spec, "ef680202")["format"], struct.pack("<iB", 1013, 25))
    assert sum(got.values()) == pytest.approx(1013.25)
    assert decode(characteristic(spec, "ef680204")["format"], bytes.fromhex("90010500")) == {"eco2": 400, "tvoc": 5}


def test_thingy_motion():
    spec = load("nordic-thingy52")
    got = decode(characteristic(spec, "ef680406")["format"], struct.pack("<9h", 0, 0, 1024, 32, 0, -64, 16, 0, 0))
    assert (got["accel_z"], got["gyro_x"], got["gyro_z"], got["compass_x"]) == (1, 1, -2, 1)
    assert decode(characteristic(spec, "ef680404")["format"], struct.pack("<4i", 1 << 30, 0, 0, 0))["w"] == 1
    assert decode(characteristic(spec, "ef680409")["format"], struct.pack("<i", 90 << 16)) == {"heading": 90}


def test_thingy_light():
    commands = characteristic(load("nordic-thingy52"), "ef680301")["commands"]
    assert encode(commands["set_color"], r=255, g=128, b=0).hex() == "01ff8000"
    assert encode(commands["breathe"], color=4, intensity=20, delay=3500).hex() == "020414ac0d"
    assert encode(commands["light_off"]) == b"\x00"


# Bluefruit


def test_bluefruit_packets_add_up():
    spec = load("adafruit-bluefruit-le")
    commands = characteristic(spec, "6e400002")["commands"]
    packets = [bytes(c["value"]) for c in commands.values() if "value" in c]
    packets += [bytes.fromhex(spec["payload_formats"][n]["example"]) for n in ("ButtonPacket", "ColorPacket")]
    for packet in packets:
        assert packet[0] == ord("!")
        assert sum(packet) & 0xFF == 0xFF
    assert bytes(commands["button_1_press"]["value"])[:4] == b"!B11"
    assert bytes(commands["up_release"]["value"])[:4] == b"!B50"


# Arduino


def test_arduino_readings():
    spec = load("arduino-nano-ble-sense")
    got = decode(characteristic(spec, "555a0002-0011")["format"], struct.pack("<3f", 0, 0.5, -1))
    assert got == {"x": 0, "y": 0.5, "z": -1}
    assert decode(characteristic(spec, "555a0002-0018")["format"], struct.pack("<4i", 1, 2, 3, 4097))["clear"] == 4097
    assert decode(characteristic(spec, "555a0002-0019")["format"], b"\x34\x12") == {"sound_level": 0x1234}


# Epson


def epson(command: int, parameters: bytes = b"") -> bytes:
    return bytes([0x1B, 0x7B, len(parameters) + 3, command]) + parameters + bytes([command + sum(parameters) & 0xFF, 0x7D])


def test_epson_commands_follow_the_framing():
    spec = load("epson-labelworks-lw600p")
    frames = [bytes(c["value"]) for c in spec["commands"].values()]
    frames.append(bytes.fromhex(spec["payload_formats"]["Command"]["example"]))
    for frame in frames:
        assert frame == epson(frame[3], frame[4:-2])


def test_epson_job_start_matches_the_drivers():
    details = load("epson-labelworks-lw600p")["protocol_details"]["job"]
    job = epson(0x40) + epson(0x7B, bytes.fromhex("00005354")) + epson(0x43, bytes([1, 0, 1, 1])) + epson(0x44, b"\x05") + epson(0x47)
    assert bytes.fromhex(details["start_sample"]) == job
    length, margin = epson(0x4C, struct.pack("<I", 0x12345678)), epson(0x54, struct.pack("<H", 0x1234))
    assert (length.hex(" "), margin.hex(" ")) == ("1b 7b 07 4c 78 56 34 12 60 7d", "1b 7b 05 54 34 12 9a 7d")
    assert length.hex(" ") in details["numbers_sample"] and margin.hex(" ") in details["numbers_sample"]


def test_epson_status():
    reply = b"@BDC ST\r\nST:00;ER:00;WR:00;RV:00;TW:03;TR:00;CT:00;OP:00;EI:00;"
    response = load("epson-labelworks-lw600p")["commands"]["request_status"]["response"]
    assert reply.startswith(bytes.fromhex(response["prefix"]))
    assert decode(response["format"], reply) == {"state": "idle", "error": "00", "tape": "12 mm"}


# Zebra


def test_zebra_requests_are_the_documented_text():
    commands = characteristic(load("zebra-zq5-mobile-printers"), "38eb4a82")["commands"]
    assert {bytes(c["value"]) for c in commands.values()} == {b"~HI", b"~HS"}


def test_zebra_status_line():
    fields = load("zebra-zq5-mobile-printers")["payload_formats"]["StatusReply"]["fields"]
    parts = "014,1,0,0406,002,0,0,0,000,0,0,1".split(",")
    got = {f["name"]: int(parts[f["index"]]) for f in fields}
    assert got == {"paper_out": 1, "paused": 0, "label_length": 406, "waiting_labels": 2, "buffer_full": 0, "too_cold": 0, "too_hot": 1}


# OM SYSTEM


def test_om_system_commands():
    spec = load("om-system-cameras")
    commands = characteristic(spec, "82f949b4")["commands"]
    assert encode(commands["start_wifi"], sequence=1) == bytes.fromhex(spec["payload_formats"]["Command"]["example"])
    for command in commands.values():
        frame = encode(command, sequence=7)
        assert frame[2] == len(frame) - 5
        assert sum(frame[3:-2]) & 0xFF == frame[-2]
        assert frame[-1] == 0


# Dual


def test_dual_binary_commands():
    commands = load("dual-xgps-receivers")["commands"]
    for name in ("pause_stream", "resume_stream"):
        frame = commands[name]["value"]
        assert frame[:2] == [0x88, 0xEE] and frame[2] == len(frame) - 4
        assert sum(frame[:-1]) & 0xFF == frame[-1]
    assert bytes(commands["request_settings"]["value"]) == b"Q000\n"


def test_dual_sentences():
    formats = load("dual-xgps-receivers")["payload_formats"]
    body, checksum = "$GPRMC,123519,A,4807.038,N,01131.000,E,022.4,084.4,230394,003.1,W*6A".split("*")
    xor = 0
    for char in body[1:]:
        xor ^= ord(char)
    assert xor == int(checksum, 16)
    parts = body.split(",")
    got = {f["name"]: parts[f["index"]] for f in formats["RmcSentence"]["fields"]}
    assert int(got["latitude"][:2]) + float(got["latitude"][2:]) / 60 == pytest.approx(48.1173)
    assert (got["north_south"], got["speed"], got["date"]) == ("N", "022.4", "230394")


def test_dual_battery_range_matches_the_sdk():
    field = next(f for f in load("dual-xgps-receivers")["payload_formats"]["DeviceStatus"]["fields"] if f["name"] == "battery_voltage")
    assert 543 * field["scale"] == pytest.approx(3.5, abs=0.001)
    assert 644 * field["scale"] == pytest.approx(4.15, abs=0.001)


# BLE-MIDI


def midi(packet: bytes) -> list[tuple[int, bytes]]:
    """Voice messages only, following the spec's parse rules."""
    assert packet[0] >> 6 == 2
    high, low, status, out, at = (packet[0] & 0x3F) << 7, None, None, [], 1
    while at < len(packet):
        if packet[at] & 0x80:
            if low is not None and packet[at] & 0x7F < low:
                high += 128
            low, at = packet[at] & 0x7F, at + 1
            if packet[at] & 0x80:
                status, at = packet[at], at + 1
        size = 1 if status >> 4 in (0xC, 0xD) else 2
        out.append(((high | low) % 8192, bytes([status]) + packet[at:at + size]))
        at += size
    return out


def test_ble_midi_examples():
    spec = load("ble-midi")
    examples = spec["protocol_details"]["examples"]
    one = bytes.fromhex(examples["note_on"].split(":")[0])
    assert one == bytes.fromhex(spec["payload_formats"]["Packet"]["example"])
    assert midi(one) == [(0, b"\x90\x3c\x40")]
    two = bytes.fromhex(examples["two_notes"].split(":")[0])
    assert midi(two) == [(8191, b"\x90\x3c\x40"), (0, b"\x90\x40\x40")]
