"""LiTime battery vectors: additive checksum and one sample reply."""
from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).parent.parent
        / "device-specs/devices/litime-bluetooth-battery.yaml"
    ).read_text()
)
REPLIES, REQUESTS = SPEC["services"][0]["characteristics"]


def test_request_checksum():
    frame = bytes(REQUESTS["commands"]["read_status"]["value"])
    assert frame[-1] == sum(frame[:-1]) & 0xFF


def test_sample_reply_decodes():
    vector = SPEC["protocol_details"]["test_vectors"]["status"]
    frame = bytes.fromhex(vector["hex"])
    assert len(frame) == frame[2] + 4
    assert frame[-1] == sum(frame[:-1]) & 0xFF
    by_name = {field["name"]: field for field in REPLIES["format"]}
    values = {}
    for name, field in by_name.items():
        raw = frame[field["offset"] : field["offset"] + field["length"]]
        signed = field["type"].startswith("int")
        values[name] = int.from_bytes(raw, "little", signed=signed)
        values[name] *= field.get("scale", 1)
    for name, want in vector["decodes_to"].items():
        assert values[name] == pytest.approx(want), name
    cells = sum(values[f"cell_{i}_voltage"] for i in range(1, 17))
    assert cells == pytest.approx(values["cell_voltage_sum"])
