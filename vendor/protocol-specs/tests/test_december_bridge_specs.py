# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the Flowtoys bridge, PetSafe collar and Keiser bike specs."""

from __future__ import annotations

import struct
from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"
WIDTH = {"uint8": "B", "uint16": "H", "uint32": "I"}


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def characteristic(spec: dict, prefix: str) -> dict:
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith(prefix))


def render(command: dict, **values: int) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for item in command["template"]:
        if isinstance(item, int):
            out += bytes([item])
            continue
        name = item.strip("{}")
        param = command["parameters"][name]
        if param.get("auto") == "checksum":
            out += bytes([sum(out[param["checksum_start"]:]) & 0xFF])
            continue
        order = ">" if param.get("endianness") == "big" else "<"
        out += struct.pack(order + WIDTH[param["type"]], values.get(name, param.get("default")))
    return out


def test_flowtoys_packets_match_the_published_examples():
    commands = characteristic(load("flowtoys-props"), "49550003")["commands"]
    first = render(commands["set_group_pattern"], group_id=0x1F37, counter=5, page=0, mode=0,
                   overrides=0x0D, saturation=128, brightness=128, speed=128)
    assert first == bytes.fromhex("1F370500000000000000008080800 00D000000 0008".replace(" ", ""))
    pattern = render(commands["set_group_pattern"], group_id=0x1F37, counter=9, page=0, mode=2,
                     overrides=0x0A, hue=128, brightness=255)
    assert pattern == bytes.fromhex("1F37090000000000000080 00FF 0000 0A 0000 00 02 08".replace(" ", ""))
    wake = render(commands["wake_packet_group"], group_id=0x1F37, counter=10)
    assert wake == bytes.fromhex("1F370A000000" + "00" * 14 + "02")
    off = render(commands["power_off_packet_group"], group_id=0x1F37, counter=11)
    assert off == bytes.fromhex("1F370B000000" + "00" * 14 + "04")


def test_flowtoys_notification_gives_group_and_counter():
    fields = {f["name"]: f for f in characteristic(load("flowtoys-props"), "49550002")["format"]}
    event = bytes.fromhex("291F3751430F0000000104000000000000000001040 8".replace(" ", ""))
    assert len(event) == 22

    def read(name):
        f = fields[name]
        return int.from_bytes(event[f["offset"]:f["offset"] + f["length"]], f.get("endianness", "little"))

    assert (read("group_id"), read("counter")) == (0x1F37, 1000273)
    assert (read("page"), read("mode"), read("flags")) == (1, 4, 8)


def test_flowtoys_text_commands_are_whole_lines():
    commands = characteristic(load("flowtoys-props"), "6e400002")["commands"]
    assert render(commands["bridge_info"]) == b"info\n"
    assert render(commands["wake_all_v2"]) == b"all.wakeUp\n"
    assert render(commands["power_off_all_v2"]) == b"all.powerOff\n"


def test_petsafe_frames():
    spec = load("petsafe-smart-dog-trainer")
    commands = characteristic(spec, "e7add780")["commands"]
    assert render(commands["tone"]) == b"U61110"
    assert render(commands["vibrate"]) == b"U61330"
    assert render(commands["static"]) == b"U61231"  # defaults to level 1
    assert render(commands["static"], level=0x30 + 15) == b"U6123?"
    assert render(commands["request_serial"]) == b"U39"
    pin = characteristic(spec, "0e7ad781-b043-4877-aae2-112855353cc2")["commands"]
    digits = {f"digit{i + 1}": ord(d) for i, d in enumerate("1234")}
    assert render(pin["unlock"], **digits) == b"U771234"
    assert render(pin["set_pin"], **digits) == b"U971234" + struct.pack(">H", sum(b"1234"))
    # The largest PIN still leaves the high byte of the sum at zero.
    assert sum(b"9999") < 256


def test_petsafe_static_warning_is_acknowledged():
    # The 10 s cap lives in the vendor app, not the collar, and the manual warns of
    # skin sores; the result of "static" is evident, so the command carries no flag.
    spec = load("petsafe-smart-dog-trainer")
    advisory = spec["device"]["safety_advisory"]
    assert advisory["severity"] == "warning"
    assert advisory["acknowledge_required"] is True
    static = characteristic(spec, "e7add780")["commands"]["static"]
    assert not static.get("advanced")
    assert "level 1" in static["description"] and "10 seconds" in static["description"]


def decode_ride(data: bytes) -> dict:
    if data[:2] == b"\x02\x01":
        data = data[2:]
    fields = {f["name"]: f for f in load("keiser-m-series")["payload_formats"]["RideBroadcast"]["fields"]}
    out = {}
    for name, field in fields.items():
        raw = data[field["index"]:field["index"] + field["length"]]
        if len(raw) == field["length"]:
            out[name] = int.from_bytes(raw, "little")
    out["firmware"] = f"{out['firmware_major']:x}.{out['firmware_minor']:02x}"
    out["kilometres"] = bool(out["distance"] & 0x8000)
    out["distance"] = (out["distance"] & 0x7FFF) / 10
    return out


def test_keiser_example_decodes():
    data = bytes.fromhex(load("keiser-m-series")["payload_formats"]["RideBroadcast"]["example"])
    ride = decode_ride(data)
    assert ride == decode_ride(b"\x02\x01" + data)
    assert ride["firmware"] == "6.24"
    assert (ride["bike_id"], ride["cadence"], ride["heart_rate"]) == (5, 900, 1500)
    assert (ride["power"], ride["energy"], ride["minutes"], ride["seconds"]) == (150, 42, 12, 30)
    assert (ride["distance"], ride["kilometres"], ride["gear"]) == (4.0, True, 14)
    assert "gear" not in decode_ride(data[:16])
