"""Check the worked examples for the myLink binary frame and beacon."""

import struct
from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/somfy-mylink.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def test_move_frame_and_xor() -> None:
    """Length, little-endian fields, packed move byte and the one-byte XOR."""
    example = DETAILS["binary_protocol"]["example"]
    device_id, pin, down, channel = 0xCC123456, 1234, 2, 0
    body = struct.pack("<HIHB", 512, device_id, pin, down << 4 | channel)
    frame = struct.pack("<H", len(body)) + body
    assert frame.hex() == example["clear_hex"]
    mask = reduce(xor, bytes.fromhex(example["xor_key_hex"]))
    assert bytes(b ^ mask for b in frame).hex() == example["sent_hex"]


def test_beacon_layout() -> None:
    """The short beacon is 36 bytes and decodes to the noted values."""
    raw = bytes.fromhex(DETAILS["beacon"]["example_hex"])
    prefix, device_id, _second, _status, _grant, rssi, *times = struct.unpack("<10sIIBIb3I", raw)
    assert prefix == b"\x11" * 10
    assert f"{device_id:08X}" == "CC000001"
    assert rssi == -60
    assert times == [1, 2, 3]
