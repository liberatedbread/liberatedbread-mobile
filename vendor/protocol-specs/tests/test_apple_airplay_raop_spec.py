# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""The two ways to write the AirPlay feature bits say the same."""

from __future__ import annotations

import base64
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs/devices/apple-airplay-raop.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def features(text: str) -> int:
    low, _, high = text.partition(",")
    return int(low, 16) | int(high or "0", 16) << 32


def test_feature_encodings():
    data = DETAILS["features"]
    example = data["example"]
    packed = base64.b64encode(features(example["features"]).to_bytes(8, "little"))
    assert packed.decode().rstrip("=") == example["fex"]
    assert features(data["example_number"]["features"]) == data["example_number"]["number"]


def test_airplay_2_rule_on_the_samples():
    samples = DETAILS["features"]["samples"]
    version_2 = {name for name, text in samples.items() if features(text) & (1 << 38 | 1 << 48)}
    assert set(samples) - version_2 == {"Apple TV 2", "AirServer"}
