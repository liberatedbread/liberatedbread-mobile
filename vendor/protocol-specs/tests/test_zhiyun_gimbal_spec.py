"""Captured ZHIYUN frames carry a CRC-16/XMODEM, low byte first."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/zhiyun-gimbal.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def crc16_xmodem(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def test_frames_have_valid_checksums():
    for text in DETAILS["test_vectors"]["frames"]:
        frame = bytes.fromhex(text)
        assert int.from_bytes(frame[2:4], "little") == len(frame) - 6
        assert int.from_bytes(frame[-2:], "little") == crc16_xmodem(frame[4:-2])
