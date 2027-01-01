"""Check the Domyos sum byte and the layout of the 26-byte status message."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/domyos-bikes-ellipticals.yaml"


def _characteristics() -> list[dict]:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    return [c for s in spec["services"] for c in s["characteristics"]]


def test_every_fixed_command_ends_with_the_sum() -> None:
    commands = next(c["commands"] for c in _characteristics() if "commands" in c)
    for name, command in commands.items():
        if "value" in command:
            value = bytes(command["value"])
            assert value[-1] == sum(value[:-1]) & 0xFF, name
    template = commands["set_resistance"]["template"]
    assert len(template) == 23
    assert template.index("{step}") == 10


def test_status_vector() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    message = bytes.fromhex(spec["protocol_details"]["test_vector"]["hex"])
    assert len(message) == 26
    assert message[-1] == sum(message[:-1]) & 0xFF
    fields = next(c["format"] for c in _characteristics() if "format" in c)
    values = {
        f["name"]: int.from_bytes(message[f["offset"] : f["offset"] + f["length"]], "big")
        * f.get("scale", 1)
        for f in fields
    }
    assert (values["speed"], values["cadence"], values["energy"]) == (25.0, 80, 100)
    assert (values["distance"], values["resistance"], values["heart_rate"]) == (3.0, 5, 120)
    assert (values["incline"], values["power"]) == (2, 120)
