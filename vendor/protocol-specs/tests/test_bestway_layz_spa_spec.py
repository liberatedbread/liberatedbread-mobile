"""The length field of the Gizwits frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/bestway-layz-spa.yaml").read_text(
        encoding="utf-8"
    )
)


def test_lengths_count_what_follows():
    for name, command in SPEC["commands"].items():
        frame = bytes.fromhex(command["body"].replace("{passcode}", b"0123456789".hex()))
        assert frame[:4] == b"\0\0\0\x03"
        assert frame[4] == len(frame) - 5, name
