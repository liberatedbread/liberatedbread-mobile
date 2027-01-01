"""Nest Protect: the match pattern fits the documented advertisement."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "nest-protect.yaml").read_text())


def test_pattern_fits_the_example():
    layout = SPEC["payload_formats"]["WeaveServiceData"]
    data = bytes.fromhex(layout["example"])
    assert len(data) == sum(f["length"] for f in layout["fields"]) == 17
    match = SPEC["device"]["identification"]["service_data"][0]
    assert data[match["offset"]:].startswith(bytes.fromhex(match["pattern"]))
    assert int.from_bytes(data[4:6], "little") == 0x235A
    assert int.from_bytes(data[6:8], "little") == 9
