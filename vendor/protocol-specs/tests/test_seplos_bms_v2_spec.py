"""Seplos V2 vectors: checksums, and a sample reply decoded with the spec's format."""
from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/seplos-bms-v2.yaml").read_text()
)
VECTORS = SPEC["protocol_details"]["test_vectors"]
REPLIES, REQUESTS = SPEC["services"][0]["characteristics"]


def crc16(data: bytes) -> bytes:
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1
        crc &= 0xFFFF
    return crc.to_bytes(2, "big")


def test_requests_carry_the_right_crc():
    for name, command in REQUESTS["commands"].items():
        if "value" not in command:
            continue
        frame = bytes(command["value"])
        assert crc16(frame[1:-3]) == frame[-3:-1], name
    for vector in VECTORS["requests"]:
        want = bytes.fromhex(vector["hex"])
        assert bytes(REQUESTS["commands"][vector["command"]]["value"]) == want


def test_sample_reply_decodes():
    frame = bytes.fromhex(VECTORS["live_data"]["hex"])
    assert crc16(frame[1:-3]) == frame[-3:-1]
    by_name = {field["name"]: field for field in REPLIES["format"]}
    for name, want in VECTORS["live_data"]["decodes_to"].items():
        field = by_name[name]
        raw = frame[field["offset"] : field["offset"] + field["length"]]
        value = int.from_bytes(raw, "big", signed=field["type"].startswith("int"))
        value = value * field.get("scale", 1) + field.get("value_offset", 0)
        assert value == pytest.approx(want), name
