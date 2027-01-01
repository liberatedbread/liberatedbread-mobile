"""Check the LaMetric streaming header example against its stated layout."""

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/lametric-time.yaml").read_text(encoding="utf-8")
)


def test_streaming_header() -> None:
    """One raw 37 by 8 picture has a 36-byte little-endian header."""
    streaming = SPEC["protocol_details"]["streaming"]
    width, height = 37, 8
    session = bytes.fromhex(streaming["example_session_id"])
    header = struct.pack("<4sH16s4B5H", b"lmsp", 1, session, 0, 0, 1, 0, 0, 0, width, height, width * height * 3)
    assert len(header) == 36
    assert header.hex() == streaming["example_header_hex"]
