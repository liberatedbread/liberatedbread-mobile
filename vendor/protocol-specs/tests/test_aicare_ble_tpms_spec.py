"""The check byte and scales of the Aicare tire sensor."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/aicare-ble-tpms.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_plain_frame():
    frame = example("PlainFrame")
    assert frame[7] == sum(frame[2:7]) & 0xFF
    fields = {f["name"]: f for f in SPEC["payload_formats"]["PlainFrame"]["fields"]}

    def read(name):
        field = fields[name]
        raw = frame[field["index"]]
        return round(raw * field.get("scale", 1) + field.get("value_offset", 0), 2)

    assert read("battery_voltage") == 3.0
    assert read("pressure") == 251.52
    assert read("temperature") == 25
