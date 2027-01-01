# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Decode the listed Turn Touch button events with the bit masks of the spec."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs/devices/turn-touch-remote.yaml"


def _decode(fields, event):
    return {f["name"] for f in fields if not event[f["offset"]] & f["mask"] and f["offset"] == 0}


def test_masks_decode_the_listed_events():
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    fields = spec["services"][0]["characteristics"][0]["format"]
    details = spec["protocol_details"]
    assert _decode(fields, bytes.fromhex(details["release"])) == set()
    for button, events in details["events"].items():
        press, double, hold = (bytes.fromhex(events[k]) for k in ("press", "double_press", "hold"))
        assert _decode(fields, press) == {f"{button}_released"}
        assert _decode(fields, double) == {f"{button}_no_double"}
        assert _decode(fields, hold) == {f"{button}_released"}
        assert (press[1], double[1], hold[1]) == (0, 0, 0xFF)
