"""Check the Uplift / Jiecang desk spec's own frame checksums.

Jiecang desk frames are 0xF1 0xF1 | opcode | length | payload | checksum | 0x7E,
with checksum = (opcode + length + sum(payload)) mod 256. Each fixed-byte command
in the spec carries a precomputed checksum; this transcribes the rule with the
standard library and asserts every such command is internally consistent. No
device is contacted.
"""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "uplift-desk-ble.yaml"


def checksum(opcode: int, length: int, payload: bytes) -> int:
    return (opcode + length + sum(payload)) & 0xFF


def _fixed_commands():
    doc = yaml.safe_load(SPEC.read_text())
    out = {}
    for service in doc["services"]:
        for char in service.get("characteristics", []):
            for name, cmd in (char.get("commands") or {}).items():
                value = cmd.get("value")
                if value:
                    out[name] = bytes(value)
    return out


def test_fixed_commands_are_well_formed_and_checksummed():
    commands = _fixed_commands()
    assert commands, "expected fixed-value commands in the spec"
    for name, frame in commands.items():
        assert frame[0:2] == bytes((0xF1, 0xF1)), name  # command sync
        assert frame[-1] == 0x7E, name  # terminator
        opcode, length = frame[2], frame[3]
        payload = frame[4:-2]
        assert length == len(payload), f"{name}: declared length vs payload"
        assert frame[-2] == checksum(opcode, length, payload), f"{name}: checksum"


def test_move_up_is_the_documented_frame():
    assert _fixed_commands()["move_up"] == bytes((0xF1, 0xF1, 0x01, 0x00, 0x01, 0x7E))
