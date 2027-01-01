"""EZVIZ's Bluetooth frame: length, byte order and checksum, against the spec's vectors."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs" / "devices" / "ezviz-camera.yaml").read_text(encoding="utf-8")
)
VECTORS = {v["name"]: bytes.fromhex(v["bytes"]) for v in SPEC["protocol_details"]["test_vectors"]}


def frame(command: str, sequence: int, length_bytes: int) -> bytes:
    rest = b"\x00\x00" + bytes([sequence]) + int(command, 16).to_bytes(2, "little")
    data = b"\xaa\x55" + (len(rest) + 1).to_bytes(length_bytes, "little") + rest
    return data + bytes([sum(data[3:]) & 0xFF])


def test_both_forms_of_the_frame():
    assert frame("0002", 0, 1) == VECTORS["command 0002, sequence 0, 1-byte length"]
    assert frame("0002", 0, 2) == VECTORS["command 0002, sequence 0, 2-byte length"]


def test_the_bound_command_is_the_vector():
    write = next(c for c in SPEC["services"][0]["characteristics"] if c["uuid"].startswith("0000fed5"))
    assert bytes(write["commands"]["get_version"]["value"]) == frame("0002", 0, 1)
