"""Decode the RainCloud spec's own status report and manual run."""

import base64
import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/melnor-raincloud.yaml").read_text()
)
VECTORS = SPEC["protocol_details"]["test_vectors"]


def decode(text: str) -> bytes:
    return base64.b64decode(text.replace("-", "+"))


def test_status_report():
    report = decode(VECTORS["status"]["base64"])
    assert report.hex() == SPEC["payload_formats"]["StatusReport"]["example"]
    hub, weekday, _, clock, unit, zones, battery, _, link = struct.unpack("<6sBBHHBBBB", report[:16])
    assert hub[::-1].hex() == "00005e005301"
    assert (weekday, clock, unit, battery, link) == (3, 7 * 60 + 44, 0xAB12, 255, 0)
    assert zones & 0x0F == 0b1000
    assert zones >> 4 == 0b0001
    assert report[16:] == bytes([0, 0, 0, 0, 0, 2])


def test_manual_run():
    frame = decode(VECTORS["manual_run"]["base64"])
    assert len(frame) == 18
    assert struct.unpack("<H4H", frame[:10]) == (0xAB12, 8 * 60, 0, 0, 0)
