"""The published CORE measurement layout against its example."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).parents[1] / "device-specs/devices/core-body-temperature-sensor.yaml"
    ).read_text(encoding="utf-8")
)


def test_example_measurement():
    example = SPEC["protocol_details"]["example"]
    data = bytes.fromhex(example["hex"])
    char = SPEC["services"][0]["characteristics"][0]
    fields = {f["name"]: f for f in char["format"]}

    def value(name):
        f = fields[name]
        raw = data[f["offset"] : f["offset"] + f["length"]]
        number = int.from_bytes(raw, "little", signed=f["type"].startswith("int"))
        return round(number * f.get("scale", 1), 2)

    assert value("core_temperature") == example["core"]
    assert value("skin_temperature") == example["skin"]
    assert value("heat_strain_index") == example["heat_strain"]
