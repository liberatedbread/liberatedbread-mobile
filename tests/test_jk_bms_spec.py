"""JK-BMS vectors: request sums, and two captured frames decoded from the spec."""

from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/jk-bms.yaml").read_text()
)
VECTORS = SPEC["protocol_details"]["test_vectors"]
CHAR = SPEC["services"][0]["characteristics"][0]


def test_every_fixed_request_has_its_sum():
    for name, command in CHAR["commands"].items():
        if "value" in command:
            frame = bytes(command["value"])
            assert len(frame) == 20 and frame[:4].hex() == "aa5590eb", name
            assert frame[19] == sum(frame[:19]) & 0xFF, name
    for vector in VECTORS["requests"]:
        want = bytes.fromhex(vector["hex"])
        assert bytes(CHAR["commands"][vector["command"]]["value"]) == want


@pytest.mark.parametrize(
    ("vector", "fields"),
    [
        ("live_32s", CHAR["format"]),
        ("live_24s", SPEC["payload_formats"]["CellInfo24S"]["fields"]),
    ],
)
def test_captured_live_frame_decodes(vector, fields):
    frame = bytes.fromhex(VECTORS[vector]["hex"])
    assert len(frame) == 300 and frame[299] == sum(frame[:299]) & 0xFF
    by_name = {field["name"]: field for field in fields}
    for name, want in VECTORS[vector]["decodes_to"].items():
        field = by_name[name]
        raw = frame[field["offset"] : field["offset"] + field["length"]]
        value = int.from_bytes(raw, "little", signed=field["type"].startswith("int"))
        assert value * field.get("scale", 1) == pytest.approx(want), name
