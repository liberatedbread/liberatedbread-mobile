"""Check the step layout of the GloryFit spec against its captured record."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/gloryfit-band.yaml"
SIZES = {"uint8": 1, "uint16": 2}


def test_step_record() -> None:
    spec = yaml.safe_load(SPEC.read_text())
    data = bytes.fromhex(spec["protocol_details"]["captured"]["steps_short"])
    fields = spec["payload_formats"]["StepsShort"]["fields"]
    got = {
        f["name"]: int.from_bytes(data[f["offset"] : f["offset"] + SIZES[f["type"]]], "big")
        for f in fields
    }
    assert got["year"] == 2026
    assert got["steps"] == 352
    assert got["run_steps"] + got["walk_steps"] == got["steps"]
