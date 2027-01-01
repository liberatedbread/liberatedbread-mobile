"""EPEVER vectors: every Modbus frame carries the right CRC."""
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/epever.yaml").read_text()
)
COMMANDS = SPEC["services"][0]["characteristics"][1]["commands"]


def crc16(data: bytes) -> bytes:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc.to_bytes(2, "little")


def test_every_frame_has_the_right_crc():
    for name, command in COMMANDS.items():
        frame = bytes(command["value"])
        assert len(frame) == 8 and crc16(frame[:-2]) == frame[-2:], name


def test_published_vectors():
    for vector in SPEC["protocol_details"]["test_vectors"]:
        frame = bytes.fromhex(vector["hex"])
        assert crc16(frame[:-2]) == frame[-2:]
        if "command" in vector:
            assert bytes(COMMANDS[vector["command"]]["value"]) == frame
        else:
            reply = bytes.fromhex(vector["reply"])
            assert crc16(reply[:-2]) == reply[-2:]
            assert int.from_bytes(reply[3:5], "big") / 100 == vector["value"]
