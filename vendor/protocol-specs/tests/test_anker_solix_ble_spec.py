"""The length and XOR byte of an Anker power station packet."""

from functools import reduce
from operator import xor
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/anker-solix-ble.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_packet_check_byte():
    frame = example("Packet")
    assert int.from_bytes(frame[2:4], "little") == len(frame)
    assert reduce(xor, frame) == 0
