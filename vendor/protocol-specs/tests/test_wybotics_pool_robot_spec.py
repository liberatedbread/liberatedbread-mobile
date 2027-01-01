"""Captured WYBOT frames end in the sum of the bytes before."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/wybotics-pool-robot.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_captured_frames_have_valid_checksums():
    for text in DETAILS["test_vectors"]["frames"]:
        frame = bytes.fromhex(text)
        assert frame[:2] == b"\xaa\x55"
        assert frame[-1] == sum(frame[:-1]) & 0xFF
