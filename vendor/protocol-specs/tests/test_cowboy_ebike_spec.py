"""The Modbus checksum on every Cowboy register write."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/cowboy-ebike.yaml").read_text(
        encoding="utf-8"
    )
)


def crc16(data: bytes) -> bytes:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc.to_bytes(2, "little")


def test_every_modbus_write_has_a_valid_checksum():
    chars = {c["uuid"][:8]: c for s in SPEC["services"] for c in s["characteristics"]}
    commands = chars["6e400002"]["commands"]
    frames = {name: bytes(c["value"]) for name, c in commands.items()}
    assert frames["lights_on"].hex() == "0a10000100010200011571"
    assert frames["auto_unlock_on"].hex() == "0a1000140001020001" + "17b4"
    for frame in frames.values():
        assert crc16(frame[:-2]) == frame[-2:]
