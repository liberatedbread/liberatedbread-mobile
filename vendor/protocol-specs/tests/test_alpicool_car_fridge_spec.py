"""The 16-bit sum on the Alpicool fridge example frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/alpicool-car-fridge.yaml").read_text(
        encoding="utf-8"
    )
)


def test_example_checksums_and_lengths():
    for text in SPEC["protocol_details"]["frame"]["examples"].values():
        frame = bytes.fromhex(text)
        assert int.from_bytes(frame[-2:], "big") == sum(frame[:-2])
        assert frame[2] == len(frame) - 3
