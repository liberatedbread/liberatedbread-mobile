"""The panel streaming message, version 2."""

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/nanoleaf.yaml").read_text(encoding="utf-8")
)


def test_stream_example():
    raw = bytes.fromhex(SPEC["protocol_details"]["streaming"]["v2_example"])
    (count,) = struct.unpack_from(">H", raw)
    panels = [struct.unpack_from(">H4BH", raw, 2 + 8 * i) for i in range(count)]
    assert len(raw) == 2 + 8 * count
    assert panels == [
        (374, 255, 0, 255, 0, 12),
        (651, 255, 255, 0, 0, 128),
        (235, 0, 255, 255, 0, 451),
    ]
