"""Gecko: the command bodies rebuild geckolib's two SPACK test packets."""
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/gecko-spa.yaml").read_text()
)


def render(command: dict, values: dict) -> bytes:
    out = b""
    for token in command["body"].split():
        if not token.startswith("{"):
            out += bytes.fromhex(token)
            continue
        name = token.strip("{}")
        kind, value = command["parameters"][name]["type"], values[name]
        if kind == "string":
            out += value.encode("latin-1")
        else:
            out += value.to_bytes(int(kind[4:]) // 8, "big")
    return out


def test_vectors_rebuild():
    for vector in SPEC["protocol_details"]["test_vectors"]:
        command = SPEC["commands"][vector["command"]]
        assert render(command, vector["values"]) == bytes.fromhex(vector["hex"])


def test_temperature_example():
    example = SPEC["protocol_details"]["temperatures"]["example"]
    assert example["raw"] / 18 == example["celsius"]
    assert (example["raw"] + 320) / 10 == example["fahrenheit"]
