"""The length and CRC of Beats control frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/beats-headphones.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def crc32(data):
    crc = 0
    for byte in data:
        crc ^= byte << 24
        for _ in range(8):
            crc = (crc << 1) ^ 0x04C11DB7 if crc & 0x80000000 else crc << 1
            crc &= 0xFFFFFFFF
    return crc ^ 0xFFFFFFFF


def test_frames():
    frames = [bytes(c["value"]) for c in SPEC["commands"].values()] + [example("Frame")]
    for frame in frames:
        assert frame[:2] == b"\xff\xb2"
        assert int.from_bytes(frame[2:4], "little") == len(frame)
        assert int.from_bytes(frame[-4:], "little") == crc32(frame[:-4])
