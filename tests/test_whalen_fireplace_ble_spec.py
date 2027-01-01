"""Whalen frames end in the sum of the bytes after the first."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/whalen-fireplace-ble.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_frames_have_valid_checksums():
    for text in DETAILS["test_vectors"]["frames"]:
        frame = bytes.fromhex(text)
        assert len(frame) == 12 and frame[0] == 0xAA
        assert frame[-1] == sum(frame[1:-1]) & 0xFF
