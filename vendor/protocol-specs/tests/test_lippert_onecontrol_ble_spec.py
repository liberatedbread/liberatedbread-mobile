"""Check the OneControl framing rules against the spec's own frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs/devices/lippert-onecontrol-ble.yaml"
    ).read_text()
)


def crc8(data: bytes) -> int:
    crc = 0x55
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8C if crc & 1 else crc >> 1
    return crc


def decode(wire: bytes) -> bytes:
    assert wire[0] == wire[-1] == 0
    body, out = wire[1:-1], b""
    assert 0 not in body
    while body:
        count, zeros = body[0] & 0x3F, body[0] >> 6
        out += body[1 : 1 + count] + bytes(zeros)
        body = body[1 + count :]
    assert crc8(out[:-1]) == out[-1]
    return out[:-1]


def test_framing_vectors():
    vectors = SPEC["protocol_details"]["framing"]["test_vectors"]
    assert vectors
    for vector in vectors:
        assert decode(bytes.fromhex(vector["wire"])).hex() == vector["payload"]
