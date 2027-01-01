"""The packed numbers in the Zentest reading."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/apera-zentest.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_reading_decodes():
    frame = example("Reading")
    raw = int.from_bytes(frame[2:4], "big") & 0x0FFF
    assert (raw - 2000) / 100 == 6.74
    temperature = int.from_bytes(frame[5:7], "big")
    assert (temperature & 0x07FF) / 10 == 25.0
