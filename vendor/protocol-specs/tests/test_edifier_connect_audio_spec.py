"""Recompute the length and checksum of every Edifier command."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/edifier-connect-audio.yaml"


def _frame(body: bytes) -> bytes:
    head = bytes([0xAA, len(body)]) + body
    return head + (sum(head) + 0x2019).to_bytes(2, "big")


def test_every_command_has_a_valid_checksum() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    values = [
        bytes(command["value"])
        for service in spec["services"]
        for item in service["characteristics"]
        for command in item.get("commands", {}).values()
        if "value" in command
    ]
    assert values
    for value in values:
        assert value == _frame(value[2:-2])
    vector = spec["protocol_details"]["test_vector"]["hex"]
    assert bytes.fromhex(vector) == _frame(b"\xd0")
