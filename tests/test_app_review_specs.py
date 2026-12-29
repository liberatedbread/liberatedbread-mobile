# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for five devices read out of their withdrawn Android apps.

PulsePet GoBone, Earin M-2, Cerevo XON SNOW-1, BlueSmart mia 2 and Nuheara IQbuds.
The encoders and decoders here follow the specs' own descriptions, and every reading
is invented.
"""

from __future__ import annotations

import functools
import struct

from catalogue import load_spec

WIDTH = {"uint8": "B", "uint16": "H", "uint32": "I", "int8": "b", "int32": "i"}


def characteristic(spec: dict, uuid: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"] == uuid)


def base(short: str) -> str:
    return f"0000{short}-0000-1000-8000-00805f9b34fb"


def render(command: dict, **values) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for item in command["template"]:
        if isinstance(item, int):
            out += bytes([item])
            continue
        param = command["parameters"][item.strip("{}")]
        order = ">" if param.get("endianness") == "big" else "<"
        out += struct.pack(order + WIDTH[param["type"]], values[item.strip("{}")])
    return out


def read(fields: list[dict], data: bytes) -> dict:
    out = {}
    for f in fields:
        raw = data[f["offset"] : f["offset"] + f["length"]]
        assert len(raw) == f["length"], f["name"]
        if f["type"] == "bytes":
            out[f["name"]] = raw
            continue
        order = ">" if f.get("endianness") == "big" else "<"
        value = struct.unpack(order + WIDTH[f["type"]], raw)[0]
        out[f["name"]] = value * f["scale"] + f["value_offset"] if "scale" in f else value
    return out


# --- GoBone -------------------------------------------------------------------


def test_gobone_commands_and_version():
    spec = load_spec("pulsepet-gobone")
    vectors = spec["protocol_details"]["test_vectors"]
    writes = characteristic(spec, "6e400002-b5a3-f393-e0a9-e50e24dcca9e")
    listens = characteristic(spec, "6e400003-b5a3-f393-e0a9-e50e24dcca9e")
    assert (writes["properties"], listens["properties"]) == (["write"], ["notify"])

    todo = writes["commands"]
    assert (
        render(todo["drive"], right=100, left=-100).hex()
        == vectors["drive_right_100_left_minus_100"]
    )
    assert render(todo["drive"], right=0, left=0) == render(todo["stop"])
    step = {"index": 2, "move": 1, "repeat": 3, "power": -100, "duration": 10, "delay": 5}
    assert render(todo["write_step"], **step).hex() == vectors["write_step"]
    assert all(bytes(c.get("value", c.get("template"))[:2]) == b"\xfa\x10" for c in todo.values())
    # Update mode must not be a button.
    assert not [n for n, c in todo.items() if c.get("value", [0] * 3)[2] == 0x7B]

    answer = bytes.fromhex(vectors["firmware_answer"])
    build = int.from_bytes(answer[5:7], "little")
    assert f"{answer[3]}-{answer[4]}-{build:02d}" == vectors["firmware_text"]


# --- Earin --------------------------------------------------------------------


def earin_line(command: str, data: bytes | None = None) -> bytes:
    line = command.encode("ascii")
    if data is not None:
        escaped = b"".join(
            bytes([0x7D, (b + 0x20) & 0xFF]) if b in (0x0D, 0x7D) else bytes([b]) for b in data
        )
        line += b" [" + bytes([len(data)]) + escaped + b"]"
    return line + b"\r"


def crc16_xmodem(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (crc << 1 ^ (0x1021 if crc & 0x8000 else 0)) & 0xFFFF
    return crc


def test_earin_lines():
    spec = load_spec("earin-m2")
    vectors = spec["protocol_details"]["test_vectors"]
    # Answers come back where the requests go; the other characteristic is events only.
    requests = characteristic(spec, "19df2d7b-c4d0-47ff-a8f4-61173f363a42")
    assert requests["properties"] == ["write", "notify"]
    lines = {name: render(c) for name, c in requests["commands"].items()}
    assert lines["read_version"].hex() == vectors["read_version"] == earin_line("GET VERSION").hex()
    assert all(x.endswith(b"\r") and b"\n" not in x for x in lines.values())
    assert all(x.startswith(b"GET ") or x == b"DO VBAT EVENT\r" for x in lines.values())

    assert earin_line("SET NAME", b"AB").hex() == vectors["set_name_AB"]
    escaped = vectors["escaped_data"]
    assert earin_line("X", bytes.fromhex(escaped["data"]))[2:-1].hex() == escaped["sent"]
    battery = vectors["battery_text"]
    this, millivolts, percent = map(int, battery["text"].split(","))
    assert (this == 1, millivolts, percent) == (
        battery["this_bud"],
        battery["millivolts"],
        battery["percent"],
    )
    update = vectors["update_crc"]
    assert f"{crc16_xmodem(bytes.fromhex(update['data'])):04x}" == update["crc"]


# --- SNOW-1 -------------------------------------------------------------------


def unpack_app(raw: bytes) -> int:
    """The app's sign rule, one off from two's complement below zero."""
    bits = len(raw) * 8 - 4
    value = int.from_bytes(raw, "big") >> 4
    return value if value <= 1 << (bits - 1) else value - ((1 << bits) + 1)


def test_snow1_readings_and_settings():
    spec = load_spec("cerevo-xon-snow-1")
    vectors = spec["protocol_details"]["test_vectors"]
    sensor = "58952982-3c22-4a8c-b826-5f50eb52"

    load = vectors["load"]
    got = read(characteristic(spec, sensor + "f1fc")["format"], bytes.fromhex(load["hex"]))
    for corner in ("right_front", "left_front", "right_back", "left_back"):
        assert unpack_app(got[f"{corner}_packed"]) == load[corner]
    assert got["timestamp_s"] == load["seconds"]
    assert len(bytes.fromhex(load["hex"])) == 17

    motion = vectors["motion"]
    for suffix in ("f1ff", "f202", "f203"):
        got = read(characteristic(spec, sensor + suffix)["format"], bytes.fromhex(motion["hex"]))
        assert [unpack_app(got[f"{a}_packed"]) for a in "xyz"] == [motion[a] for a in "xyz"]

    clock = vectors["set_time"]
    set_time = characteristic(spec, sensor + "f201")["commands"]["set_time"]
    assert (
        render(set_time, seconds=clock["seconds"], fraction=clock["fraction"]).hex() == clock["hex"]
    )

    setting = "e7cb5f6a-e8be-47b1-b75b-12c716d567a"
    assert characteristic(spec, setting + "2")["commands"]["flash_on"]["value"] == [0x01]
    assert characteristic(spec, setting + "4")["commands"]["auto_off_on"]["value"] == [0x0F]


# --- mia 2 --------------------------------------------------------------------


def test_mia2_feeds():
    spec = load_spec("bluesmart-mia-2")
    vectors = spec["protocol_details"]["test_vectors"]

    feed = vectors["stored_feed"]
    got = read(characteristic(spec, base("ffd2"))["format"], bytes.fromhex(feed["hex"]))
    assert got["record_id"] == feed["record_id"]
    assert got["end_time"] - got["start_time"] == feed["seconds"]
    assert int(got["milk_temperature"]) == feed["temperature_c"]
    assert got["weight_raw"] == feed["weight_raw"]
    assert int(got["weight_raw"] * float(feed["scale_factor"])) == feed["weight"]

    now = vectors["current_feed"]
    got = read(characteristic(spec, base("ffd5"))["format"], bytes.fromhex(now["hex"]))
    assert (got["state"], got["angle"], got["bottle_id"]) == (
        now["state"],
        now["angle"],
        now["bottle_id"],
    )
    assert int(got["milk_temperature"]) == now["temperature_c"]

    clock, zone = vectors["set_time"], vectors["set_timezone"]
    set_time = characteristic(spec, base("ffa2"))["commands"]["set_time"]
    assert render(set_time, unix_time=clock["seconds"]).hex() == clock["hex"]
    set_zone = characteristic(spec, base("ffa9"))["commands"]["set_timezone"]
    assert render(set_zone, offset_seconds=zone["seconds"]).hex() == zone["hex"]


def test_mia2_baby_id_is_read_only():
    baby = characteristic(load_spec("bluesmart-mia-2"), base("ffd4"))
    assert baby["properties"] == ["read"]
    assert "commands" not in baby


# --- IQbuds -------------------------------------------------------------------


def gaia(command: int, data: bytes = b"", checksum: bool = False) -> bytes:
    frame = struct.pack(">BBBBHH", 0xFF, 1, checksum, len(data), 0x043A, command) + data
    return frame + bytes([functools.reduce(int.__xor__, frame)]) if checksum else frame


def test_iqbuds_frames():
    spec = load_spec("nuheara-iqbuds")
    vectors = spec["protocol_details"]["test_vectors"]
    todo = spec["commands"]
    assert render(todo["read_battery"]).hex() == vectors["battery_request"] == gaia(0x0201).hex()
    assert gaia(0x0305, checksum=True).hex() == vectors["checksummed_request"]

    answer = bytes.fromhex(vectors["battery_answer"]["hex"])
    got = read(todo["read_battery"]["response"]["format"], answer)
    assert (got["status"], got["battery_percent"]) == (0, vectors["battery_answer"]["percent"])
    framing = spec["bluetooth_classic"]["serial"]["framing"]
    assert answer[framing["length_offset"]] + framing["length_adjust"] == len(answer)

    serial = bytes.fromhex(spec["payload_formats"]["SerialNumber"]["example"])
    assert serial == gaia(0x8105, b"\x00\x01TEST0001")
    got = read(todo["read_left_serial"]["response"]["format"], serial)
    assert (got["status"], serial[10 : 10 + serial[3] - 2]) == (0, b"TEST0001")

    tap = vectors["tap_setting"]
    first, second = bytes.fromhex(tap["hex"])
    assert ("left", "right", "both")[first >> 6] == tap["side"]
    assert (first & 0x3F, second >> 4, second & 0x0F) == (
        tap["action"],
        tap["gesture"],
        tap["when"],
    )


def test_iqbuds_sends_only_reads():
    """Sound, hearing-test and firmware commands stay out of the command list."""
    reads = set(load_spec("nuheara-iqbuds")["protocol_details"]["gaia"]["more_reads"].values())
    reads |= {0x0100, 0x0105, 0x0106, 0x0201, 0x0303, 0x0305, 0x0307}
    for name, command in load_spec("nuheara-iqbuds")["commands"].items():
        frame = bytes(command["value"])
        number = int.from_bytes(frame[6:8], "big")
        assert frame == gaia(number) and number in reads, name
