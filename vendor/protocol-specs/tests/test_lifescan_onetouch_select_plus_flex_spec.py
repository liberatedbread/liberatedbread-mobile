# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Holds the OneTouch Select Plus Flex frames to the spec's own rules."""

from __future__ import annotations

import struct
from datetime import datetime, timedelta
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parent.parent
        / "device-specs/devices/lifescan-onetouch-select-plus-flex.yaml"
    ).read_text(encoding="utf-8")
)


def crc16(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def payload(frame: bytes) -> bytes:
    assert frame[1] == 0x02 and frame[-3] == 0x03
    assert struct.unpack_from("<H", frame, 2)[0] == len(frame) - 1
    assert struct.unpack_from("<H", frame, len(frame) - 2)[0] == crc16(frame[1:-2])
    return frame[5:-3]


def test_every_frame_has_a_valid_length_and_crc() -> None:
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    frames = [bytes(c["value"]) for c in commands.values()]
    frames += [bytes.fromhex(f["example"]) for f in SPEC["payload_formats"].values()]
    details = SPEC["protocol_details"]
    frames += [bytes.fromhex(x) for x in details["record_request"]["examples"].values()]
    frames.append(bytes.fromhex(details["clock_write"]["example"]))
    assert len(frames) == 14
    for frame in frames:
        payload(frame)


def test_replies_decode_to_the_published_values() -> None:
    formats = SPEC["payload_formats"]
    epoch = datetime(2000, 1, 1)
    clock = payload(bytes.fromhex(formats["TimeReply"]["example"]))
    seconds = struct.unpack_from("<I", clock, 1)[0]
    assert epoch + timedelta(seconds=seconds) == datetime(2026, 1, 4, 18, 18, 22)
    second = "02 02 18 00 04 06 3a 00 00 06 00 14 e3 ac 23 dd 00 00 00 fd 0a 00 03 98 66"
    assert any(second in rule for rule in formats["RecordReply"]["parse_rules"])
    for text, offset, index, day, value in (
        (formats["RecordReply"]["example"], 61, 3, 18, 92),
        (second, 58, 6, 19, 221),
    ):
        record = payload(bytes.fromhex(text))
        assert record[0] == 0x06 and len(record) == 17
        assert struct.unpack_from("<H", record, 1)[0] == offset
        when, got = struct.unpack_from("<IH", record, 6)
        assert struct.unpack_from("<H", record, 4)[0] == index
        assert (epoch + timedelta(seconds=when)).date() == datetime(2018, 12, day).date()
        assert got == value
