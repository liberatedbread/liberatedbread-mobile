"""Recon Snow2: positions, speed and temperature in a trip file record."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "recon-snow2-hud.yaml").read_text())


def _degrees(raw: bytes) -> float:
    a, b, c = (byte & 0x7F for byte in raw[1:])
    value = raw[0] + (a * 10000 + b * 100 + c) / 600000
    return round(-value if raw[1] & 0x80 else value, 6)


def test_record_vectors():
    vectors = SPEC["protocol_details"]["rib_vectors"]
    fields = {f["name"]: f for f in SPEC["payload_formats"]["RibRecord"]["fields"]}
    for name in ("north", "south"):
        assert _degrees(bytes.fromhex(vectors[name]["bytes"])) == vectors[name]["degrees"]
    speed = vectors["speed"]
    assert round(speed["raw"] * fields["speed"]["scale"], 1) == speed["km_per_h"]
    assert speed["raw"] / 36 == speed["m_per_s"]
    temperature = vectors["temperature"]
    assert temperature["raw"] + fields["temperature"]["value_offset"] == temperature["celsius"]
