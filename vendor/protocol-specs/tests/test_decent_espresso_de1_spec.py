"""The DE1 spec's layouts, checked against hand-built frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/decent-espresso-de1.yaml").read_text()
)
CHARS = {c["uuid"][4:8]: c for c in SPEC["services"][0]["characteristics"]}


def decode(name, frame):
    out = {}
    for field in CHARS[name]["format"]:
        raw = frame[field["offset"] : field["offset"] + field["length"]]
        value = int.from_bytes(
            raw, field.get("endianness", "little"), signed=field["type"][0] == "i"
        )
        out[field["name"]] = value * field.get("scale", 1)
    return out


def test_live_layouts_are_contiguous():
    for name, size in {"a001": 18, "a00b": 9, "a00d": 19, "a011": 4, "a013": 28}.items():
        end = 0
        for field in CHARS[name]["format"]:
            assert field["offset"] == end, (name, field["name"])
            end += field["length"]
        assert end == size


def test_shot_sample_scaling():
    frame = bytes.fromhex("0064 9000 2000 5c00 5d8000 5d00 5d80 90 20 03 96")
    got = decode("a00d", frame)
    assert got["group_pressure"] == 9.0
    assert got["group_flow"] == 2.0
    assert got["head_temperature"] == 93.5
    assert got["pressure_target"] == 9.0
    assert got["steam_temperature"] == 150


def test_register_write_counts_bytes_and_read_counts_words():
    write = CHARS["a006"]["commands"]["usb_charger_on"]["value"]
    read = CHARS["a005"]["commands"]["read_machine_model"]["value"]
    assert (len(write), write[0], write[1:5]) == (20, 4, [0x80, 0x38, 0x54, 1])
    assert (len(read), read[0], read[1:4]) == (20, 0, [0x80, 0x00, 0x0C])
