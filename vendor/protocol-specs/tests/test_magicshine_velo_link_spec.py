"""The Velo Link frame: length and CRC-16."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/magicshine-velo-link.yaml").read_text(encoding="utf-8")
)


def commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            yield from characteristic.get("commands", {}).items()


def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def test_commands_carry_the_right_length_and_crc():
    assert crc16(b"123456789") == 0x31C3
    frames = {name: bytes(c["value"]) for name, c in commands()}
    for frame in frames.values():
        assert frame[:2] == b"\xaa\x02"
        assert frame[2] == len(frame) - 9
        assert frame[11] == len(frame) - 14
        assert int.from_bytes(frame[-2:], "little") == crc16(frame[:-2])
    vector = SPEC["protocol_details"]["test_vector"]["light_on"]
    assert frames["light_on"].hex() == vector
