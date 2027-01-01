"""Qstarz BT-Q1000X: every logger command carries a correct NMEA checksum."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/qstarz-bt-q1000x.yaml").read_text(encoding="utf-8")
)


def checksum(body: bytes) -> bytes:
    return b"%02X" % reduce(xor, body)


def test_commands_and_read_example_have_valid_checksums():
    lines = [bytes(command["value"]) for command in SPEC["commands"].values()]
    lines.append(
        SPEC["protocol_details"]["track_download"]["example"]["request"].encode() + b"\r\n"
    )
    for line in lines:
        assert line.startswith(b"$") and line.endswith(b"\r\n")
        body, _, digits = line[1:-2].partition(b"*")
        assert digits == checksum(body), line
