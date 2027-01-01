"""Decode the example Bluetooth name of the HPE Instant On spec."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/hpe-instant-on.yaml"


def decode(name: str, alphabet: str) -> bytes:
    out = b""
    for start in range(0, len(name), 5):
        number = 0
        for letter in name[start : start + 5]:
            number = number * 85 + alphabet.index(letter)
        out += number.to_bytes(4, "big")
    return out


def test_example_name() -> None:
    info = yaml.safe_load(SPEC.read_text())["protocol_details"]["bluetooth_name"]
    example = info["example"]
    assert len(set(info["alphabet"])) == 85
    assert len(example["name"]) == 25
    data = decode(example["name"], info["alphabet"])
    assert int.from_bytes(data[0:2], "little") == example["major"]
    assert int.from_bytes(data[2:4], "little") == example["minor"]
    assert data[5:11][::-1].hex(":") == example["address"]
    assert int.from_bytes(data[11:15], "little") == example["uptime"]
