"""Check the Flywheel home bike spec's own XOR framing vector.

ICG/Life Fitness frames are FF | L | id | payload | checksum | 0x55, where the
checksum is the XOR (from 0) of bytes 1..L inclusive — the length byte, the id
and the payload — with the 0xFF sync byte excluded. This transcribes that rule
with the standard library and asserts the spec's own example frame. No device is
contacted.
"""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "flywheel-home-bike.yaml"


def xor_checksum(data: bytes) -> int:
    acc = 0
    for byte in data:
        acc ^= byte
    return acc


def _find_example(node):
    """Return the first 'example' value that looks like an FF.. frame."""
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "example" and isinstance(value, str) and value.replace(" ", "").lower().startswith("ff"):
                return value
            found = _find_example(value)
            if found:
                return found
    elif isinstance(node, list):
        for item in node:
            found = _find_example(item)
            if found:
                return found
    return None


def _example_frame() -> bytes:
    doc = yaml.safe_load(SPEC.read_text())
    example = _find_example(doc)
    assert example, "no FF.. example frame found in the spec"
    return bytes.fromhex(example.replace(" ", ""))


def test_xor_checksum_matches_spec_example():
    frame = _example_frame()
    assert frame[0] == 0xFF, "sync byte"
    assert frame[-1] == 0x55, "end byte"
    length = frame[1]  # L
    # checksum is XOR of bytes 1..L inclusive; it sits at index L+1; 0x55 follows.
    assert len(frame) == length + 3
    assert xor_checksum(frame[1 : length + 1]) == frame[length + 1]
