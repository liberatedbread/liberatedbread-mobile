"""The Xiaomi serial frame in the spec is well formed."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/xiaomi-wear-bands.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_version_question():
    ask = DETAILS["serial_frame"]["ask_version"]
    frame = bytes.fromhex(ask["bytes"])
    flags = int.from_bytes(frame[3:5], "little")
    assert frame[:3] == b"\xba\xdc\xfe" and frame[-1] == 0xEF
    assert flags == 1 << 15 | 1 << 14
    assert int.from_bytes(frame[5:7], "little") == len(frame) - 8
    assert frame[8] == ask["counter"]


def test_session_start_checksum():
    frame = bytes.fromhex(DETAILS["serial_frame_v2"]["start_session"])
    data = frame[8:]
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    assert frame[:3] == b"\xa5\xa5\x02"
    assert int.from_bytes(frame[4:6], "little") == len(data)
    assert int.from_bytes(frame[6:8], "little") == crc
