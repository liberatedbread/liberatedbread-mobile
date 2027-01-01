"""Check the Carrier bus CRC and the blower register layout."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/carrier-infinity.yaml").read_text()
)
VECTORS = [
    bytes.fromhex(vector["hex"])
    for vector in SPEC["protocol_details"]["frame"]["test_vectors"]
]


def crc16_arc(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def test_frames_pass_the_crc():
    assert crc16_arc(b"123456789") == 0xBB3D
    for frame in VECTORS:
        assert len(frame) == 8 + frame[4] + 2
        assert crc16_arc(frame[:-2]) == int.from_bytes(frame[-2:], "little")


def test_blower_register_offsets():
    message = next(m for m in SPEC["bus"]["messages"] if m["name"] == "0306_blower")
    rpm_at, airflow_at = (field["offset"] for field in message["fields"])
    register = VECTORS[1][8 + 3 : -2]
    assert int.from_bytes(register[rpm_at : rpm_at + 2], "big") == 800
    assert int.from_bytes(register[airflow_at : airflow_at + 2], "big") == 900
