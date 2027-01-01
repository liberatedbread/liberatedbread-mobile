"""Parrot Flower Power: the raw-to-unit formulas."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
VECTORS = yaml.safe_load((DEVICES / "parrot-flower-power.yaml").read_text())["protocol_details"][
    "conversions"
]["vectors"]


def _temperature(raw: int) -> float:
    value = 3.044e-8 * raw**3 - 8.038e-5 * raw**2 + 0.1149 * raw - 30.45
    return min(55.0, max(-10.0, value))


def _moisture(raw: int) -> float:
    h = 11.4293 + (1.0698e-9 * raw**4 - 1.52538e-6 * raw**3 + 8.66976e-4 * raw**2 - 0.169422 * raw)
    return min(60.0, max(0.0, 100 * (4.5e-6 * h**3 - 5.5e-4 * h**2 + 0.0292 * h - 0.053)))


def test_conversions():
    assert (
        round(_temperature(VECTORS["temperature"]["raw"]), 2) == VECTORS["temperature"]["celsius"]
    )
    for name in ("moisture", "moisture_at_the_limit"):
        assert round(_moisture(VECTORS[name]["raw"]), 2) == VECTORS[name]["percent"]
