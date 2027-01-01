"""Check the iConsole+ sum and decode the captured rower status."""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/iconsole-fitness-equipment.yaml"


def load() -> dict:
    return yaml.safe_load(SPEC.read_text())


def test_frames_end_in_their_sum() -> None:
    spec = load()
    session = spec["protocol_details"]["rower_session"]
    frames = [bytes.fromhex(text) for text in session["sent"] + session["received"]]
    commands = spec["services"][0]["characteristics"][0]["commands"].values()
    frames += [bytes(command["value"]) for command in commands if "value" in command]
    for frame in frames:
        assert sum(frame[:-1]) & 0xFF == frame[-1]


def test_captured_commands_are_the_sent_frames() -> None:
    spec = load()
    sent = spec["protocol_details"]["rower_session"]["sent"]
    commands = spec["services"][0]["characteristics"][0]["commands"].values()
    for command in commands:
        if "value" in command:
            assert bytes(command["value"]).hex() in sent


def test_rower_status_decodes() -> None:
    spec = load()
    frame = bytes.fromhex(spec["protocol_details"]["rower_session"]["received"][-1])
    fields = spec["payload_formats"]["RowerStatus"]["fields"]
    values = {}
    for field in fields:
        raw = [byte - 1 for byte in frame[field["offset"] :][: field.get("length", 1)]]
        values[field["name"]] = raw[0] if len(raw) == 1 else raw[0] * 100 + raw[1]
    assert values["minutes"] == 0
    assert values["seconds"] == 30
    assert values["distance"] == 30
    assert values["power"] == 35
