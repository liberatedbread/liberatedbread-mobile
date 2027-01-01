"""The eFIRE frame: length, command, data and an XOR."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/napoleon-efire.yaml").read_text(encoding="utf-8")
)


def commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            yield from characteristic.get("commands", {}).items()


def check(frame):
    assert frame[0] == 0xAB and frame[-1] == 0x55
    assert frame[2] == len(frame) - 3
    xor = 0
    for byte in frame[2:-2]:
        xor ^= byte
    assert xor == frame[-2]


def test_vectors_and_fixed_commands():
    for vector in SPEC["protocol_details"]["test_vectors"]:
        check(bytes.fromhex(vector))
    fixed = [bytes(c["value"]) for _, c in commands() if "value" in c]
    assert fixed
    for frame in fixed:
        check(frame)
