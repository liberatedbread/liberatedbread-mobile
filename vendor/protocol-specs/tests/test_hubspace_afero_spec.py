# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Check the two serial check bytes in the Hubspace (Afero) spec."""

from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs" / "devices" / "hubspace-afero.yaml"


def _spec() -> dict:
    return yaml.safe_load(SPEC.read_text(encoding="utf-8"))


def test_fan_messages_end_in_an_xor() -> None:
    spec = _spec()
    examples = {
        name: bytes.fromhex(text)
        for name, text in spec["protocol_details"]["examples"].items()
        if not name.startswith("afpro")
    }
    request = next(m for m in spec["bus"]["messages"] if m["name"] == "status_request")
    for frame in [*examples.values(), bytes.fromhex(request["request"])]:
        assert frame[0] == 0x20
        assert reduce(xor, frame[:-1]) == frame[-1]
    assert examples["speed_20_percent"][2] == 20
    assert examples["status_100_percent_up"][4] == 100
    assert examples["status_100_percent_up"][10] == 0x80


def test_afpro_sync_ends_in_a_sum() -> None:
    frame = bytes.fromhex(_spec()["protocol_details"]["examples"]["afpro_request_to_send_11_bytes"])
    assert len(frame) == 6
    assert int.from_bytes(frame[1:3], "little") == 11
    assert sum(frame[:-1]) & 0xFF == frame[-1]
