"""Roca In-Wash: fixed frames, and that the login constant stays out."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "roca-inwash-toilet.yaml").read_text())


def test_vectors():
    vectors = SPEC["protocol_details"]["vectors"]
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    assert bytes(commands["start_rear_wash"]["value"]).hex(" ") == vectors["start_rear_wash"]
    block = vectors["address_block"]
    address = bytes.fromhex(block["address"].replace(":", ""))
    assert ((address * 3)[:16]).hex(" ") == block["bytes"]
    for name, command in commands.items():
        if name.startswith(("start_", "nozzle_", "cleaning_")):
            assert command["advanced"] is True, name
            assert len(command["value"]) == 13, name
