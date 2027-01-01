# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Tone Master Pro frames hold one protocol buffer of the stated length."""

from __future__ import annotations

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs/devices/fender-tone-master-pro.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
COMMANDS = SPEC["services"][0]["characteristics"][0]["commands"]


def fields(data: bytes) -> dict[int, object]:
    """Read one level of a protocol buffer."""

    def varint(at: int) -> tuple[int, int]:
        value = shift = 0
        while True:
            value |= (data[at] & 0x7F) << shift
            shift += 7
            at += 1
            if not data[at - 1] & 0x80:
                return value, at

    out: dict[int, object] = {}
    at = 0
    while at < len(data):
        key, at = varint(at)
        if key & 7 == 0:
            out[key >> 3], at = varint(at)
        elif key & 7 == 5:
            out[key >> 3], at = struct.unpack("<f", data[at : at + 4])[0], at + 4
        else:
            size, at = varint(at)
            out[key >> 3], at = data[at : at + size], at + size
            assert len(out[key >> 3]) == size
    return out


def message(frame: bytes) -> tuple[int, int, dict[int, object]]:
    """The outer field, the inner field, and the values inside."""
    assert frame[0] == 0x35
    assert int.from_bytes(frame[1:3], "big") == len(frame) - 3
    ((outer, part),) = fields(frame[3:]).items()
    ((inner, values),) = fields(part).items()
    return outer, inner, fields(values)


def test_every_command_is_a_whole_frame():
    for name, command in COMMANDS.items():
        raw: list[int] = []
        for item in command.get("value") or command["template"]:
            if isinstance(item, str):
                kind = command["parameters"][item.strip("{}")]["type"]
                raw += [0] * (4 if kind == "float32" else 1)
            else:
                raw.append(item)
        outer, _, _ = message(bytes(raw))
        assert outer != 1, f"{name} is a factory test message"


def test_examples():
    frames = {
        k: bytes.fromhex(v) for k, v in DETAILS["examples"].items() if not k.endswith("meaning")
    }
    assert frames["connect"] == bytes(COMMANDS["connect"]["value"])
    assert message(frames["load_preset_slot_5"]) == (2, 10, {6: 5})
    assert message(frames["load_scene_2"]) == (2, 101, {1: 2})
    assert message(frames["change_parameter"]) == (2, 12, {1: b"g", 2: b"n", 3: b"gain", 5: 0.5})
