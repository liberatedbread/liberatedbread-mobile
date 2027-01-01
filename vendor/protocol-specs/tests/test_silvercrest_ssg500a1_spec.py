"""The Silvercrest SSG500A1 frame: lengths and checksum of the recorded examples."""

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/silvercrest-ssg500a1.yaml"


def crc8(data: bytes) -> int:
    crc = 0xFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xB8 if crc & 1 else crc >> 1  # b8 is 1d reflected
    return crc


def test_example_frames() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    examples = spec["protocol_details"]["frame"]["examples"]
    assert examples
    for name, text in examples.items():
        frame = bytes.fromhex(text)
        assert frame[0] == 0xBA, name
        assert int.from_bytes(frame[2:4], "big") == len(frame) - 8, name
        assert int.from_bytes(frame[11:13], "big") == len(frame) - 13, name
        assert frame[5] == crc8(frame[8:]), name
