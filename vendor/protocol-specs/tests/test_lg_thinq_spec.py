"""Rebuild the LG Hom-Bot registration frame from the spec's description."""

import binascii
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]


def test_registration_frame_has_length_and_xmodem_crc():
    spec = yaml.safe_load((ROOT / "device-specs/devices/lg-thinq.yaml").read_text())
    frame = spec["protocol_details"]["hombot"]["registration_frame"]
    message = frame["example_message"].encode()
    head = b"\xaa" + len(message).to_bytes(2, "big") + message
    crc = binascii.crc_hqx(head, 0).to_bytes(2, "big")
    assert (head + crc + b"\xbb").hex() == frame["example"]
