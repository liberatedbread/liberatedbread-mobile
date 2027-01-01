"""Canary's set-up frame: header, length and CRC-8, against the spec's vectors."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs" / "devices" / "canary-camera.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
VECTORS = [bytes.fromhex(v["bytes"]) for v in DETAILS["test_vectors"]]


def crc8(data: bytes) -> int:
    value = DETAILS["frame"]["crc8"]["start"]
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = (value << 1 ^ DETAILS["frame"]["crc8"]["polynomial"] if value & 0x80 else value << 1) & 0xFF
    return value


def frame(counter: int, kind: int, payload: bytes) -> bytes:
    data = bytes([0xCC, 0xC0 | counter & 0x0F, kind, len(payload)]) + payload
    return data + bytes([crc8(data)])


def test_message_and_receipt():
    assert frame(0, 7, b"\x01\x02\x03") == VECTORS[0]
    assert frame(0, 0x80 | 7, b"") == VECTORS[1]
