"""Garmin Varia V2: the published example decodes to the documented vehicle."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/garmin-varia.yaml").read_text()
)


def _signed(value, bits):
    return value - (1 << bits) if value >> (bits - 1) else value


def test_v2_example_target():
    layout = SPEC["payload_formats"]["RadarV2Target"]
    frame = bytes.fromhex(layout["example"])
    assert int.from_bytes(frame[:2], "little") & 0b101 == 0
    body = frame[2:]
    fields = {f["name"]: f for f in layout["fields"]}
    assert len(body) == sum(f["length"] for f in fields.values()) == 9

    def raw(name):
        start = fields[name]["index"]
        return int.from_bytes(body[start : start + fields[name]["length"]], "little")

    packed = raw("packed_position")
    assert raw("target_id") == 5
    assert raw("target_class") == 23
    assert _signed(packed & 0x7FF, 11) == 15  # 1.5 m right
    assert _signed(packed >> 11, 13) == 456  # 45.6 m behind
    assert _signed(raw("closing_speed"), 8) * fields["closing_speed"]["scale"] == -5.0
    assert raw("side_speed") == 0x80
