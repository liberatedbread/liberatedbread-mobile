"""Brother ScanNCut: one path in a cutting file."""

import struct
from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "brother-scanncut.yaml").read_text())


def test_path_vector_is_a_closed_square():
    raw = bytes.fromhex(SPEC["protocol_details"]["path_vector"]["hex"])
    # open-fcm and fcmlib both read a length of 4 in front of the tool.
    tool_length, tool, outlines, stones, size = struct.unpack_from("<5I", raw)
    assert (tool_length, tool, outlines, stones, size) == (4, 2, 1, 0, 0x3F000000)
    start = struct.unpack_from("<2i", raw, 20)
    kind, count = struct.unpack_from("<2I", raw, 28)
    assert (kind, count) == (0, 4)
    ends = list(struct.iter_unpack("<2i", raw[36:]))
    assert len(ends) == count
    assert ends[-1] == start == (-500, -500)
    assert {abs(v) for point in ends for v in point} == {500}  # 10 mm in 0.01 mm
