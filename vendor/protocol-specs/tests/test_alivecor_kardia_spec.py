"""The unlock code a KardiaMobile 6L expects."""

from hashlib import sha256
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/alivecor-kardia.yaml").read_text(
        encoding="utf-8"
    )
)


def test_unlock_code_comes_from_the_name():
    unlock = SPEC["protocol_details"]["unlock"]
    digest = sha256(b"Triangle" + unlock["example_name"].encode()).hexdigest()
    assert unlock["example_text"] == "M2 K" + digest[:16]


def test_start_commands_are_ascii():
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    assert bytes(commands["start_six_lead"]["template"][:-1]) == b"M2 K"
