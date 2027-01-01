"""Check the frame checksum of the Kärcher washer spec."""

from __future__ import annotations


from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).parents[1] / "device-specs/devices/karcher-smart-control-washers.yaml"
    ).read_text()
)


def crc16(data: bytes, poly: int, *, reflected: bool) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte if reflected else byte << 8
        for _ in range(8):
            if reflected:
                crc = (crc >> 1) ^ (poly if crc & 1 else 0)
            else:
                crc = ((crc << 1) ^ (poly if crc & 0x8000 else 0)) & 0xFFFF
    return crc


def commands() -> list[bytes]:
    return [
        bytes(cmd["value"])
        for service in SPEC["services"]
        for char in service.get("characteristics", [])
        for cmd in char.get("commands", {}).values()
        if "value" in cmd
    ]


def test_frame_checksums() -> None:
    frames = [bytes.fromhex(v) for v in SPEC["protocol_details"]["message"]["examples"].values()]
    frames += commands()
    assert len(frames) > 2
    for frame in frames:
        want = int.from_bytes(frame[-2:], "little")
        assert crc16(frame[:-2], 0x1021, reflected=False) == want, frame.hex()
