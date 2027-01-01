"""Boogey Lights GEN1: both of the app's checksums."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "boogey-lights-gen1.yaml").read_text())


def _checksum(text: str) -> str:
    return f"{-sum(ord(c) for c in text.upper()) & 0xFF:02X}"


def test_both_checksums_match_the_vectors():
    vectors = SPEC["protocol_details"]["vectors"]
    for name in ("full_white", "lights_off", "full_green"):
        text = vectors[name]["without_checksum"]
        assert _checksum(text[1:]) == vectors[name]["prefix_left_out"]
        assert _checksum(text) == vectors[name]["prefix_included"]


def test_fixed_commands_use_the_main_checksum():
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    for command, vector in (("lights_on", "full_white"), ("lights_off", "lights_off")):
        text = SPEC["protocol_details"]["vectors"][vector]["without_checksum"]
        sent = bytes(commands[command]["value"]).decode()
        assert sent == f"{text}{_checksum(text[1:])};"
        assert sent in commands[command]["description"]
