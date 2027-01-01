"""The pairing answer: address field XOR code."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/masterbuilt-smoker.yaml").read_text(encoding="utf-8")
)


def test_pairing_example():
    example = SPEC["protocol_details"]["pairing_example"]
    field = bytes.fromhex(example["address_field"])
    code = bytes.fromhex(example["code"])
    answer = bytes(a ^ b for a, b in zip(field, code, strict=True))
    assert b"\x0e\x08" + answer == bytes.fromhex(example["write"])
