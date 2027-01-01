"""Decode every command of the FluvalSmart spec and check its XOR byte."""

from functools import reduce
from operator import xor
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/fluval-smart-lights.yaml"


def _decode(sent: bytes) -> bytes:
    key = sent[0] ^ sent[2]
    plain = bytes(b ^ key for b in sent[3:])
    assert sent[1] == (len(plain) + 1) ^ 0x54
    return plain


def test_every_command_decodes_to_a_valid_frame() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    commands = {
        name: command
        for service in spec["services"]
        for item in service["characteristics"]
        for name, command in item.get("commands", {}).items()
    }
    assert commands
    for name, command in commands.items():
        plain = _decode(bytes(command["value"]))
        assert plain[0] == 0x68, name
        assert reduce(xor, plain) == 0, name
    assert _decode(bytes(commands["on"]["value"])) == bytes.fromhex("68 03 01 6a")
