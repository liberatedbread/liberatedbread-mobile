"""Boogey Lights GEN2: the trailing XOR and the spec's own vectors."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "boogey-lights-gen2.yaml").read_text())
COMMANDS = SPEC["services"][0]["characteristics"][0]["commands"]


def _xor(data: bytes) -> int:
    out = 0
    for byte in data:
        out ^= byte
    return out


def _frame(command: int, length: int, payload: bytes) -> bytes:
    body = bytes([0x24, 0x6C, 0x79, 0x40, 1, command, length]) + payload + bytes(4)
    return body + bytes([_xor(body), 0x71, 0x21])


def test_vectors_and_fixed_commands():
    vectors = SPEC["protocol_details"]["vectors"]
    on = _frame(0x12, 5, bytes([0x41, 0, 0, 0, 0]))
    red = bytes([1, 1, 1, 0, 255, 255]) + bytes(8)
    assert on == bytes.fromhex(vectors["all_rgb_on"])
    assert on == bytes(COMMANDS["all_rgb_on"]["value"])
    assert _frame(0x01, 14, red) == bytes.fromhex(vectors["zone_1_red_full"])
    for name in ("all_rgb_off", "cancel_timer"):
        value = bytes(COMMANDS[name]["value"])
        assert value[-3] == _xor(value[:-3]), name


def test_templates_hold_the_declared_payload():
    for name, command in COMMANDS.items():
        if name == "check_password":
            assert len(command["template"]) == 7 + 4 + 1 + 4 + 3
        elif name == "change_password":
            assert len(command["template"]) == 7 + 2 + 4 + 3
        else:
            frame = command.get("template") or command["value"]
            # The timer's length byte is one short in the app; the spec says so.
            extra = 1 if frame[5] == 0x11 else 0
            assert len(frame) == 7 + frame[6] + extra + 4 + 3, name
