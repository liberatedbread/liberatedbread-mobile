"""The binary Wi-Fi setup message of the Catlink devices."""

from functools import reduce
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/catlink-pet-devices.yaml").read_text(
        encoding="utf-8"
    )
)


def test_binary_setup_example():
    frame = bytes.fromhex(SPEC["protocol_details"]["wifi_setup"]["binary"]["example_pure_3"])
    body = frame[3:-1]
    assert frame[0] == 0xFC
    assert int.from_bytes(frame[1:3], "big") == len(body)
    assert reduce(lambda a, b: a ^ b, frame[1:-1]) == frame[-1]
    assert body == bytes.fromhex("0001 020000000001 01 6014 6000") + b"home,secret"
