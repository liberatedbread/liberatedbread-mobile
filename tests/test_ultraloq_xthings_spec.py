"""Plain Ultraloq messages carry a CRC-8/MAXIM."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/ultraloq-xthings.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def crc8_maxim(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8C if crc & 1 else crc >> 1
    return crc


def test_plain_messages_have_valid_checksums():
    for text in DETAILS["test_vectors"]["frames"]:
        frame = bytes.fromhex(text)
        assert frame[0] == 0x7F
        assert int.from_bytes(frame[1:3], "little") == len(frame) - 3
        assert frame[-1] == crc8_maxim(frame[3:-1])
