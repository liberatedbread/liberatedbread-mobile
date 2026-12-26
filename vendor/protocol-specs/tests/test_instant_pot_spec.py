# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Holds the Instant Pot Smart spec's frames to its own checksum rule.

`device-specs/devices/instant-pot-smart-bluetooth.yaml` says every command
frame is 20 bytes and its last byte makes the whole frame sum to 0 mod 256
(telemetry is assumed to follow, but no source validates it). This
transcribes that rule with the standard library alone and checks the fixed
frames, the templates rendered with the spec's own worked examples, and the
clock encoding the spec spells out.
"""

from __future__ import annotations

import struct
from datetime import datetime
from pathlib import Path

import pytest
import yaml

SPEC_PATH = (
    Path(__file__).resolve().parent.parent
    / "device-specs" / "devices" / "instant-pot-smart-bluetooth.yaml"
)
COMMAND_UUID = "0000dab1-0000-1000-8000-00805f9b34fb"


def check(body: list[int]) -> int:
    return (-sum(body)) & 0xFF


@pytest.fixture(scope="module")
def commands() -> dict:
    spec = yaml.safe_load(SPEC_PATH.read_text())
    for service in spec["services"]:
        for char in service["characteristics"]:
            if char["uuid"] == COMMAND_UUID:
                return char["commands"]
    raise AssertionError("command characteristic not found")


def render(template: list, params: dict) -> list[int]:
    out = []
    for item in template:
        if isinstance(item, int):
            out.append(item)
        elif item == "{check}":
            out.append(check(out))
        else:
            value = params[item.strip("{}")]
            out.extend(value) if isinstance(value, bytes) else out.append(value)
    return out


def test_fixed_frames_sum_to_zero(commands):
    for name, command in commands.items():
        if "value" in command:
            frame = command["value"]
            assert len(frame) == 20, name
            assert frame[:4] in ([0xAA, 0x55, 0x5A, 0x01], [0xBC, 0x00, 0x20, 0x80]), name
            assert sum(frame) % 256 == 0, name


def test_templates_render_the_worked_examples(commands):
    manual = render(commands["pressure_cook"]["template"], {"pressure": 0x30, "hours": 0, "minutes": 30})
    assert bytes(manual).hex() == "aa555a010c20300000001e00000000000000002c"
    soup = render(
        commands["start_program"]["template"],
        {"program": 0x0A, "mode": 0x70, "hours": 0, "minutes": 30},
    )
    assert bytes(soup).hex() == "aa555a010a20700000001e0000000000000000ee"


def test_clock_example_is_little_endian_seconds_since_2001():
    seconds = int((datetime(2024, 10, 17, 12, 0, 0) - datetime(2001, 1, 1)).total_seconds())
    assert struct.pack("<I", seconds).hex() == "c033c12c"
    assert "c0 33 c1 2c" in SPEC_PATH.read_text()


def test_delay_goes_in_its_own_bytes_and_leaves_the_mode_alone(commands):
    frame = render(
        commands["start_program_delayed"]["template"],
        {"program": 0x0A, "timer": 0x11, "mode": 0x70, "delay_hours": 2,
         "delay_minutes": 0, "hours": 0, "minutes": 30},
    )
    assert bytes(frame).hex()[:22] == "aa555a010a11700200001e"
    assert sum(frame) % 256 == 0 and frame[-1] == 0xFB
    assert frame[6] == 0x70 and frame[7:9] == [2, 0]


def test_history_request_is_a_full_frame(commands):
    frame = render(commands["query_history"]["template"], {"since": struct.pack("<I", 1)})
    assert len(frame) == 20 and sum(frame) % 256 == 0
    assert bytes(frame[:8]).hex() == "bc00200a01000000"


def decode_state(frame: bytes) -> dict:
    spec = yaml.safe_load(SPEC_PATH.read_text())
    char = next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"].startswith("0000dab2"))
    match = char["format_match"]
    if frame[match["offset"]] != match["value"]:
        return {}
    out = {}
    for field in char["format"]:
        raw = frame[field["offset"]]
        mask = field.get("mask")
        if mask:
            raw = (raw & mask) >> ((mask & -mask).bit_length() - 1)
        out[field["name"]] = field["values"].get(raw, raw) if "values" in field else raw
    return out


def test_state_is_byte_five_and_byte_four_is_the_program():
    # Made up: soup cooking at high pressure, then the same cooker switched off.
    cooking = bytes.fromhex("aa5540020a20700000001eb18010000000000000")
    got = decode_state(cooking)
    assert (got["program"], got["work_state"], got["pressure_state"]) == ("soup", "cooking", "high_pressure")
    assert (got["heating_level"], got["fault"]) == (16, "none")
    off = decode_state(bytes.fromhex("aa5540020e000000000000500000000000000000"))
    assert (off["program"], off["work_state"], off["pressure_state"]) == ("off", "off", "lid_open")


def test_timer_change_frame_is_not_read_as_state():
    assert decode_state(bytes.fromhex("aa5540600100020000000000000000000000000000")) == {}


def test_program_starts_carry_a_warning_and_are_not_advanced(commands):
    for name in ("pressure_cook", "keep_warm", "start_program", "start_program_delayed"):
        assert not commands[name].get("advanced"), name
        assert commands[name]["notes"], name
    assert not commands["cancel"].get("advanced")
