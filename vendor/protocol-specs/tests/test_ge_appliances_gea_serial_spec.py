"""Check the GEA frames of the GE Appliances spec."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/ge-appliances-gea-serial.yaml"


def _check_value(data: bytes) -> bytes:
    crc = 0x1021
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ (0x1021 if crc & 0x8000 else 0)) & 0xFFFF
    return crc.to_bytes(2, "big")


def _frame(destination: int, source: int, payload: bytes) -> bytes:
    body = bytes([destination, len(payload) + 7, source]) + payload
    escaped = bytearray()
    for byte in body + _check_value(body):
        if 0xE0 <= byte <= 0xE3:
            escaped.append(0xE0)
        escaped.append(byte)
    return b"\xe2" + bytes(escaped) + b"\xe3"


def test_check_value_matches_the_test_in_the_library_of_the_maker() -> None:
    assert _frame(0x45, 0xAD, b"").hex() == "e24507ad7d39e3"


def test_frames_in_the_spec() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    frames = spec["protocol_details"]["test_frames"]
    payloads = {
        "read_model_number": bytes.fromhex("a0010001"),
        "read_appliance_type": bytes.fromhex("a0010008"),
        "subscribe_all": bytes.fromhex("a40100"),
    }
    assert frames.keys() == payloads.keys()
    for name, payload in payloads.items():
        assert bytes.fromhex(frames[name]) == _frame(0xC0, 0xE4, payload), name
