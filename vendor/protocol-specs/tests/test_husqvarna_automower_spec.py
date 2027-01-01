"""Check the frame length and both CRC-8 bytes of the Automower examples."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/husqvarna-automower.yaml"


def crc8(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8C if crc & 1 else crc >> 1
    return crc


def test_example_frames_are_well_formed() -> None:
    spec = yaml.safe_load(SPEC.read_text())
    examples = spec["protocol_details"]["examples"]
    frames = [
        bytes.fromhex(examples[name])
        for name in ("open_link", "choose_protocol", "enter_pin_1234", "get_state")
    ]
    frames.append(bytes(spec["services"][0]["characteristics"][0]["commands"]["open_link"]["value"]))
    for frame in frames:
        assert frame[:2] == bytes.fromhex("02fd")
        assert frame[-1] == 3
        assert int.from_bytes(frame[2:4], "little") == len(frame) - 4
        assert crc8(frame[1:9]) == frame[9]
        assert crc8(frame[1:-2]) == frame[-2]
