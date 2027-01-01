# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Sony headphone frames: sum, escape and acknowledgement."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs/devices/sony-headphones-mdr.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
ESCAPED = {0x2C: 0x3C, 0x2D: 0x3D, 0x2E: 0x3E}


def unescape(body: bytes) -> bytes:
    out, data = bytearray(), iter(body)
    for byte in data:
        out.append(ESCAPED[next(data)] if byte == 0x3D else byte)
    return bytes(out)


def check(frame: bytes) -> bytes:
    """Return the payload of a frame that is still escaped."""
    assert (frame[0], frame[-1]) == (0x3E, 0x3C)
    body = unescape(frame[1:-1])
    assert sum(body[:-1]) & 0xFF == body[-1]
    payload = body[6:-1]
    assert int.from_bytes(body[2:6], "big") == len(payload)
    return payload


def test_examples_have_a_right_length_and_sum():
    plain = {k: v for k, v in DETAILS["examples"].items() if isinstance(v, str)}
    assert plain
    for text in plain.values():
        check(bytes.fromhex(text))
    for name in ("ack_for_sequence_0", "ack_for_sequence_1"):
        assert check(bytes.fromhex(DETAILS["session"][name])) == b""


def test_escape_example():
    example = DETAILS["examples"]["escape"]
    raw = bytes.fromhex(example["unescaped"])
    assert check(bytes.fromhex(example["sent"])) == raw[7:-2] == b"\x3e\x3d\x3c"
