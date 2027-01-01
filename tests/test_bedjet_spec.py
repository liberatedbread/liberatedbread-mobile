"""The inverted sum at the end of BedJet frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/bedjet.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_checksums_and_lengths():
    for name in ("StatusPacket", "V2Command"):
        frame = example(name)
        assert frame[-1] == (sum(frame[:-1]) & 0xFF) ^ 0xFF
        assert frame[1] == len(frame) - 3
