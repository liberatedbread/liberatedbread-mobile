"""The Dolphin Plus frame: length and 16-bit sum."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/maytronics-dolphin-plus.yaml").read_text(encoding="utf-8")
)


def commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            yield from characteristic.get("commands", {}).items()


def test_commands_carry_the_right_length_and_sum():
    frames = {name: bytes(c["value"]) for name, c in commands()}
    for frame in frames.values():
        assert frame[:2] == b"\xab\x03"
        assert int.from_bytes(frame[5:7], "big") == len(frame) - 9
        assert int.from_bytes(frame[-2:], "big") == sum(frame[:-2]) & 0xFFFF
    assert frames["start"].hex() == SPEC["protocol_details"]["test_vector"]["start"]
