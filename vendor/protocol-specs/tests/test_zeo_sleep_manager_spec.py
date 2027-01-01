"""Zeo headband: frame layout and CRC-16/CCITT-FALSE."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/zeo-sleep-manager.yaml"))


def crc(data: bytes) -> int:
    value = 0xFFFF
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = ((value << 1) ^ 0x1021 if value & 0x8000 else value << 1) & 0xFFFF
    return value


def test_commands_are_valid_frames():
    assert crc(b"123456789") == 0x29B1
    numbers = SPEC["protocol_details"]["command_numbers"]
    for name, command in SPEC["commands"].items():
        frame = bytes(command["value"])
        assert frame[:4] == b"HMSG"
        assert int.from_bytes(frame[4:6], "little") == crc(frame[6:]), name
        assert int.from_bytes(frame[10:12], "little") == len(frame) - 12
        assert frame[12] in numbers
