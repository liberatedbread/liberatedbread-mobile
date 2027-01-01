"""Libratone Zipp: every command body is a well-formed message."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "libratone-zipp.yaml").read_text())


def _message(kind: int, command: int, text: str = "") -> bytes:
    head = bytes([0xAA, 0xAA, kind]) + command.to_bytes(2, "big") + bytes([0, 0x12, 0x34])
    return head + len(text).to_bytes(2, "big") + text.encode()


def test_vectors():
    vectors = SPEC["protocol_details"]["vectors"]
    assert _message(1, 64).hex(" ") == vectors["read_volume"]
    assert _message(2, 40, "PLAY").hex(" ") == vectors["play"]
    assert _message(2, 64, "35").hex(" ") == vectors["set_volume_35"]
    assert _message(2, 3, "192.168.1.50,3333").hex(" ") == vectors["register_192_168_1_50"]


def test_command_bodies():
    for name, command in SPEC["commands"].items():
        body = bytes.fromhex(command["body"])
        number = int.from_bytes(body[3:5], "big")
        assert body == _message(body[2], number, body[10:].decode()), name
    for name, text in (("next_track", "NEXT"), ("play_pause", "TOGGL"), ("unmute", "UNMUTE")):
        assert bytes.fromhex(SPEC["commands"][name]["body"]) == _message(2, 40, text)
