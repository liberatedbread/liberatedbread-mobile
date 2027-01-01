"""Huawei watch: frame length and CRC-16/XMODEM."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/huawei-watch-fit-4.yaml"))


def crc(data: bytes) -> int:
    value = 0
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = ((value << 1) ^ 0x1021 if value & 0x8000 else value << 1) & 0xFFFF
    return value


def test_commands_are_valid_frames():
    for name, command in SPEC["commands"].items():
        frame = bytes(command["value"])
        assert frame[0] == 0x5A
        assert int.from_bytes(frame[1:3], "big") == len(frame) - 5, name
        assert int.from_bytes(frame[-2:], "big") == crc(frame[:-2]), name


def test_the_recorded_frame_is_unchanged():
    recorded = "5a000b0001010100020003000400f13b"
    assert bytes(SPEC["commands"]["link_parameters"]["value"]).hex() == recorded
