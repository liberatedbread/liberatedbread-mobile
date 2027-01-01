"""Trace: a relative point in an ARZ recording."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
VECTOR = yaml.safe_load((DEVICES / "trace-snow-tracker.yaml").read_text())["protocol_details"]["arz_vector"]


def test_relative_point():
    full, relative = (line.split(",") for line in VECTOR["lines"])
    assert (full[0], relative[0]) == ("H", "D")
    assert VECTOR["result"] == {
        "time_ms": int(full[1]) + int(relative[1]),
        "latitude": float(full[2]) + int(relative[2]) / 1e6,
        "longitude": float(full[3]) + int(relative[3]) / 1e6,
        "height_m": float(full[4]) + int(relative[4]) / 10,
        "speed_m_per_s": float(relative[5]),
        "direction_degrees": int(relative[6]),
    }
