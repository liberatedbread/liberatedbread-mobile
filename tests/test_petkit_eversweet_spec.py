# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Holds the PETKIT Eversweet command frames and state example to the spec."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parent.parent / "device-specs/devices/petkit-eversweet.yaml"
    ).read_text(encoding="utf-8")
)


def frame(command: int, data: bytes, kind: int = 1, sequence: int = 0) -> bytes:
    head = bytes([0xFA, 0xFC, 0xFD, command, kind, sequence])
    return head + len(data).to_bytes(2, "little") + data + b"\xfb"


def test_command_frames_follow_the_layout() -> None:
    commands = SPEC["services"][0]["characteristics"][1]["commands"]
    for name, command in commands.items():
        sent = bytes(command["value"])
        assert sent == frame(sent[3], sent[8:-1], sent[4]), name
    assert bytes(commands["get_state"]["value"])[3] == 210
    assert bytes(commands["power_off"]["value"])[8] == 0
    # A published two-byte payload, to pin the little-endian length.
    assert frame(210, b"\x01\x02", sequence=0xFF).hex() == "fafcfdd201ff02000102fb"


def test_state_example_decodes_big_endian() -> None:
    data = bytes.fromhex(SPEC["payload_formats"]["StateGeneric"]["example"])
    assert (data[0], data[1], data[11]) == (1, 1, 1)
    assert int.from_bytes(data[6:10], "big") == 3600
    assert data[10] == 85
    assert int.from_bytes(data[12:16], "big") == 60
