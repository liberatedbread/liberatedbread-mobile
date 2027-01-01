# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Poshiji command frames: length and sum."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC_PATH = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "poshiji-esl.yaml"
DETAILS = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))["protocol_details"]


def command(body: bytes) -> str:
    frame = b"XTE\x01" + bytes([len(body) + 6, sum(body) & 0xFF]) + body
    return frame.hex(" ")


def test_command_vectors():
    vectors = DETAILS["vectors"]
    assert command(b"\x01" + (30000).to_bytes(4, "big")) == vectors["start_30000_bytes"]
    assert command(b"\x04\x00") == vectors["finish"]
