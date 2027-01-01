"""The Roland checksum on the BOSS Katana example messages."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/boss-katana-gen3.yaml").read_text(
        encoding="utf-8"
    )
)


def test_example_checksums():
    for text in SPEC["protocol_details"]["message"]["examples"].values():
        frame = bytes.fromhex(text)
        assert sum(frame[7:-1]) % 128 == 0


def test_examples_use_the_current_sound_area():
    """The app's address map puts the current sound at 20 00 00 00."""
    examples = SPEC["protocol_details"]["message"]["examples"]
    assert bytes.fromhex(examples["read_name"])[7:11] == bytes.fromhex("20000000")
    assert bytes.fromhex(examples["set_gain_50"])[7:11] == bytes.fromhex("20000600")
