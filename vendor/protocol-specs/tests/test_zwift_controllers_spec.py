"""Zwift controllers: the published example messages decode as the spec says."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/zwift-controllers.yaml").read_text()
)


def _varint(data, pos):
    value = shift = 0
    while True:
        byte = data[pos]
        value |= (byte & 0x7F) << shift
        pos, shift = pos + 1, shift + 7
        if byte < 0x80:
            return value, pos


def _fields(data):
    """Yield (field number, value) from a protobuf body."""
    pos = 0
    while pos < len(data):
        tag, pos = _varint(data, pos)
        value, pos = _varint(data, pos)
        if tag & 7 == 2:
            value, pos = data[pos : pos + value], pos + value
        else:
            assert tag & 7 == 0
        yield tag >> 3, value


def test_ride_example_is_only_the_left_button():
    message = bytes.fromhex(SPEC["payload_formats"]["RideButtons"]["example"])
    fields = dict(_fields(message[1:]))
    pressed = ~fields[1] & 0xFFFFFFFF
    bits = SPEC["protocol_details"]["ride_button_bits"]["bits"]
    assert [name for name, bit in bits.items() if pressed & bit] == ["left"]
    paddles = [dict(_fields(p)) for _, p in _fields(fields[2])]
    assert [(p[1], p[2]) for p in paddles] == [(0, 0), (1, 0), (2, 0), (3, 0)]


def test_click_and_battery_examples():
    examples = SPEC["protocol_details"]["click_examples"]
    decoded = {k: dict(_fields(bytes.fromhex(v)[1:])) for k, v in examples.items()}
    assert decoded["plus_pressed"] == {1: 0, 2: 1}
    assert decoded["minus_pressed"] == {1: 1, 2: 0}
    battery = bytes.fromhex(SPEC["payload_formats"]["Battery"]["example"])
    assert dict(_fields(battery[1:])) == {2: 93}
