"""The older Magicshine frame: length and XOR."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/magicshine-legacy-lights.yaml").read_text(encoding="utf-8")
)


def commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            yield from characteristic.get("commands", {}).items()


def test_commands_carry_the_right_length_and_xor():
    frames = {name: bytes(c["value"]) for name, c in commands()}
    for frame in frames.values():
        assert frame[0] == 0xDE and frame[-1] == 0xED
        assert frame[1] == len(frame)
        xor = 0
        for byte in frame[1:-2]:
            xor ^= byte
        assert xor == frame[-2]
    for name, vector in SPEC["protocol_details"]["test_vectors"].items():
        assert frames[name].hex() == vector
