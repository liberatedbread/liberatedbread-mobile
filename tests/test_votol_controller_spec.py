"""Votol frames end in the XOR of the bytes before, then 0d."""

from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/votol-controller.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_frames_have_valid_checksums():
    for text in DETAILS["test_vectors"]["frames"]:
        frame = bytes.fromhex(text)
        assert len(frame) == 24 and frame[-1] == 0x0D
        assert frame[22] == reduce(xor, frame[:22])
