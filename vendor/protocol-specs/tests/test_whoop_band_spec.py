"""WHOOP 4.0 frames in the spec carry correct checksums."""

import zlib
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/whoop-band.yaml"
COMMAND_CHAR = "61080002-8d6d-82b8-614a-1c8cb0f8dcc6"


def crc8(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def assert_frame(frame: bytes) -> None:
    length = int.from_bytes(frame[1:3], "little")
    assert frame[0] == 0xAA
    assert len(frame) == length + 4
    assert frame[3] == crc8(frame[1:3])
    assert int.from_bytes(frame[-4:], "little") == zlib.crc32(frame[4:-4])


def load() -> dict:
    return yaml.safe_load(SPEC.read_text())


def test_command_and_published_frames_are_valid():
    spec = load()
    chars = [c for s in spec["services"] for c in s["characteristics"]]
    commands = next(c for c in chars if c["uuid"] == COMMAND_CHAR)["commands"]
    for command in commands.values():
        assert_frame(bytes(command["value"]))
    for frame in spec["protocol_details"]["test_vectors"]["frames"]:
        assert_frame(bytes.fromhex(frame))


def test_live_frame_decodes():
    live = load()["protocol_details"]["test_vectors"]["live"]
    frame = bytes.fromhex(live["frame"])
    assert_frame(frame)
    assert int.from_bytes(frame[6:10], "little") == live["time"]
    assert frame[12] == live["heart_rate"]
    assert int.from_bytes(frame[14:16], "little") == live["beat_interval"]
