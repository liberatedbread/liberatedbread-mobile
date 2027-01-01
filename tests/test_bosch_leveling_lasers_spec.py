"""The one-byte checksum on the Bosch laser request."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/bosch-leveling-lasers.yaml").read_text(
        encoding="utf-8"
    )
)


def crc8(data: bytes) -> int:
    crc = 0xAA
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0xA6) & 0xFF if crc & 0x80 else crc << 1
    return crc


def test_state_request_checksum():
    frame = bytes.fromhex(SPEC["protocol_details"]["frame"]["example_hex"])
    assert crc8(frame[:-1]) == frame[-1]


def test_every_fixed_command_checksum():
    for service in SPEC["services"]:
        for characteristic in service["characteristics"]:
            for name, command in characteristic.get("commands", {}).items():
                *body, check = command["value"]
                assert crc8(bytes(body)) == check, name
                assert body[2] == len(body) - 3, name
