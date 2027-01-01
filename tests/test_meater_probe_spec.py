"""MEATER temperature arithmetic, checked against the spec's samples."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).parents[1] / "device-specs/devices"


def load(stem):
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text())


def read(field, data):
    raw = data[field["offset"] : field["offset"] + field["length"]]
    return int.from_bytes(raw, "little", signed=field["type"].startswith("int"))


def test_original_probe_samples():
    spec = load("meater-probe")
    fields = {f["name"]: f for f in spec["services"][0]["characteristics"][0]["format"]}
    for sample in spec["protocol_details"]["samples"]:
        data = bytes.fromhex(sample["hex"])
        tip_field = fields["tip_temperature"]
        tip = read(tip_field, data)
        assert tip * tip_field["scale"] + tip_field["value_offset"] == sample["tip_c"]
        ambient, offset = (
            read(fields["ambient_raw"], data),
            read(fields["ambient_offset_raw"], data),
        )
        extra = max(0, (ambient - min(48, offset)) * 16 * 589 / 1487)
        assert round((tip + extra + 8) / 16, 4) == sample["ambient_c"]


def test_newer_probe_layout():
    spec = load("meater-2-plus")
    fields = spec["services"][0]["characteristics"][0]["format"]
    assert [(f["offset"], f["type"], f["scale"]) for f in fields] == [
        (i * 2, "int16", 0.03125) for i in range(6)
    ]
