"""Check length and sum of the Hohem gimbal frames."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/hohem-gimbal.yaml"


def test_frames_are_well_formed() -> None:
    spec = yaml.safe_load(SPEC.read_text())
    commands = spec["services"][0]["characteristics"][0]["commands"].values()
    frames = [bytes(command["value"]) for command in commands]
    replies = spec["protocol_details"]["captured_replies"]
    frames += [bytes.fromhex(replies[name]) for name in ("bluetooth_version", "center")]
    for frame in frames:
        assert frame[:2] == bytes.fromhex("aa55")
        assert int.from_bytes(frame[2:4], "little") == len(frame) - 2
        assert sum(frame[2:-2]) & 0xFF == frame[-2]
        assert frame[-1] == 0xFF
