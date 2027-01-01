"""Robo Wunderkind command frames: the two length bytes must fit the message."""

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/robo-wunderkind.yaml"


def test_command_lengths() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    checked = 0
    for characteristic in spec["services"][0]["characteristics"]:
        for name, command in characteristic.get("commands", {}).items():
            items = command.get("value") or command["template"]
            wide = [
                f"{{{key}}}"
                for key, p in command.get("parameters", {}).items()
                if p["type"] == "uint16"
            ]
            size = len(items) + sum(item in wide for item in items)
            assert items[0] == size - 1, name
            if name != "get_build":  # the maker's client sends 01 here with no data
                assert items[2] == size - 3, name
            checked += 1
    assert checked
