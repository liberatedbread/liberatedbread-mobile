# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Checks both Sleep Number frame formats against the frames in the spec."""

from __future__ import annotations

import zlib
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parent.parent / "device-specs/devices/sleep-number-sleepiq.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def text_of(frame: bytes) -> str:
    assert frame.startswith(b"fUzIoN")
    assert int.from_bytes(frame[6:10], "little") == len(frame)
    assert int.from_bytes(frame[-4:], "little") == zlib.crc32(frame[:-4])
    return frame[10:-4].decode("ascii")


def test_text_frames() -> None:
    example = DETAILS["newer_beds"]["example"]
    frame = bytes.fromhex(example["frame"])
    assert len(frame) == 31 and text_of(frame) == example["text"]
    commands = next(
        c["commands"] for c in SPEC["services"][0]["characteristics"] if "commands" in c
    )
    for name, command in commands.items():
        text = text_of(bytes(command["value"]))
        assert text[4] == " ", name
        assert f"Text: {text.rstrip()}." in command["description"]


def test_binary_frames() -> None:
    examples = DETAILS["older_beds"]["examples"]
    frames = [bytes.fromhex(v) for k, v in examples.items() if k != "note"]
    assert len(frames) == 4
    for frame in frames:
        total = weighted = 0
        for byte in frame[2:-2]:
            total += byte
            weighted += total
        assert frame[:2] == b"\x16\x16"
        assert frame[11] & 0x0F == len(frame) - 14
        assert int.from_bytes(frame[-2:], "big") == weighted & 0xFFFF
