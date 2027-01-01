"""Axpert questions carry a CRC-16/XMODEM with three avoided bytes."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/voltronic-axpert.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def crc16_xmodem(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def test_questions_have_valid_checksums():
    for name, text in DETAILS["test_vectors"]["frames"].items():
        crc = crc16_xmodem(name.encode()).to_bytes(2, "big")
        crc = bytes(byte + 1 if byte in b"(\r\n" else byte for byte in crc)
        assert bytes.fromhex(text) == name.encode() + crc + b"\r"
