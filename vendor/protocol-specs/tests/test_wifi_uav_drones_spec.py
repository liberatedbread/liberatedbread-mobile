"""The neutral control bytes of WiFi UAV drones carry a valid checksum."""

from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/wifi-uav-drones.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_neutral_control_bytes():
    frame = bytes.fromhex(DETAILS["control"]["neutral"])
    assert len(frame) == 20
    assert frame[:2] == b"\x66\x14" and frame[-1] == 0x99
    assert frame[18] == reduce(xor, frame[2:8])
