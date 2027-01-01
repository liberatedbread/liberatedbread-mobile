"""The older Dolphin frame: 19 bytes ending in a CRC-8."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/maytronics-dolphin-legacy.yaml").read_text(encoding="utf-8")
)


def commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            yield from characteristic.get("commands", {}).items()


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0xD8 if crc & 0x80 else crc << 1) & 0xFF
    return crc


def test_commands_carry_the_right_crc():
    frames = {name: bytes(c["value"]) for name, c in commands()}
    for frame in frames.values():
        assert len(frame) == 19 and frame[0] == 0xAB
        assert frame[-1] == crc8(frame[:-1])
    assert frames["start"].hex() == SPEC["protocol_details"]["test_vector"]["start"]
