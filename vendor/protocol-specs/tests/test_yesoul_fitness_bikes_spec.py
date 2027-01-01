"""Captured YESOUL frames fit the checksum rule in the spec."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/yesoul-fitness-bikes.yaml"
DATA = yaml.safe_load(SPEC.read_text())
DETAILS = DATA["protocol_details"]


def test_captured_frames_have_valid_checksums():
    for text in DETAILS["test_vectors"]["frames"]:
        frame = bytes.fromhex(text)
        assert len(frame) == 12 and frame[:2] == b"\x51\x1c"
        total = int.from_bytes(frame[2:4], "big") + frame[4] + frame[6]
        total += int.from_bytes(frame[7:9], "big")
        assert int.from_bytes(frame[9:11], "big") == total & 0xFFFF


def test_hello_is_what_the_phone_writes():
    # The bike answers f5 10 10 20 f6 to a read. The phone writes the other one.
    commands = DATA["services"][0]["characteristics"][0]["commands"]
    assert bytes(commands["hello"]["value"]).hex() == "f5202040f6"


def test_display_setting_example_has_its_crc():
    frame = bytes.fromhex(DETAILS["display_settings"]["example"])
    crc = 0xFFFF
    for byte in frame[1:-3]:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8408 if crc & 1 else crc >> 1
    assert frame[-3:-1] == crc.to_bytes(2, "little")
