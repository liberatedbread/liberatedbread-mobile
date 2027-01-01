"""Check the login example of the Ellipse lock spec."""

from __future__ import annotations

import hashlib
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/lattis-ellipse.yaml").read_text()
)


def find_example(node: object) -> dict:
    if isinstance(node, dict):
        if "challenge_key" in node.get("example", {}):
            return node["example"]
        for value in node.values():
            if found := find_example(value):
                return found
    return {}


def test_challenge_answer() -> None:
    example = find_example(SPEC["protocol_details"])
    key = bytes.fromhex(example["challenge_key"])
    assert len(key) == 32
    answer = hashlib.sha256(key + bytes.fromhex(example["challenge"])).hexdigest()
    assert answer == example["answer"]
