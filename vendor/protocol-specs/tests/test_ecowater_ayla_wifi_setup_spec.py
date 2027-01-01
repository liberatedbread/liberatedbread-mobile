"""Check that the Ayla setup messages have no gaps or overlaps."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/ecowater-ayla-wifi-setup.yaml"


def test_join_message_and_replies_are_contiguous() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    position = 0
    for place in spec["protocol_details"]["join_message"]:
        first, _, last = place.split()[1].partition("-")
        assert int(first) == position
        position = int(last or first) + 1
    assert position == 105
    lengths = []
    for service in spec["services"]:
        for item in service["characteristics"]:
            if "format" in item:
                position = 0
                for field in item["format"]:
                    assert field["offset"] == position
                    position += field["length"]
                lengths.append(position)
    assert lengths == [43, 35]
