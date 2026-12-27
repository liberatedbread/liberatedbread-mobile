import json
from pathlib import Path

import pytest
import yaml


SPEC_PATH = Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "openevse.yaml"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
COMMANDS = SPEC["commands"]


def _endpoint(method: str, path: str) -> dict:
    return next(
        endpoint
        for endpoint in SPEC["http_endpoints"]
        if (endpoint["method"], endpoint["path"]) == (method, path)
    )


@pytest.mark.parametrize(
    ("command_name", "expected"),
    [
        ("pause", {"state": "disabled"}),
        ("resume", {"state": "active"}),
        ("set_current", {"state": "active", "charge_current": 16}),
    ],
)
def test_override_command_bodies(command_name: str, expected: dict) -> None:
    command = COMMANDS[command_name]
    assert (command["method"], command["path"]) == ("POST", "/override")
    rendered = command["body"].replace("{amps}", "16")
    assert json.loads(rendered) == expected


@pytest.mark.parametrize("command_name", ["set_current", "resume"])
def test_active_state_commands_say_they_start_charging(command_name: str) -> None:
    """Resuming is ordinary; the mains current limit is the hazard."""
    command = COMMANDS[command_name]
    assert bool(command.get("advanced")) is (command_name == "set_current")
    reason = (command.get("advanced_reason") or command["notes"]).lower()
    assert "active" in reason
    assert "start" in reason
    assert "charging" in reason


def test_generic_override_endpoint_is_advanced() -> None:
    endpoint = _endpoint("POST", "/override")
    assert endpoint["advanced"] is True
    reason = endpoint["advanced_reason"].lower()
    assert "active" in reason
    assert "start" in reason
    assert "charging" in reason


def test_pause_is_an_ordinary_documented_force_stop() -> None:
    pause = COMMANDS["pause"]
    assert pause["advanced"] is False
    assert "advanced_reason" not in pause
    description = pause["description"].lower()
    assert "force-stop" in description
    assert "disabled" in description
    assert "override sleep" not in description


def test_every_override_write_requires_readback() -> None:
    readback = SPEC["protocol_details"]["override_safety"]["post_write_readback"]
    assert readback["required"] is True
    assert readback["any_of"] == [
        {"method": "GET", "path": "/override"},
        {"method": "GET", "path": "/status"},
    ]
    for command in COMMANDS.values():
        assert "GET /override or GET /status" in command["description"]
    assert "GET /override or GET /status" in _endpoint("POST", "/override")["description"]


def test_current_is_clamped_to_installation_and_device_limits() -> None:
    capacity = SPEC["protocol_details"]["override_safety"]["charge_current_capacity"]
    assert capacity["clamp_required"] is True
    assert capacity["limits"] == ["installation", "device"]
    amps = COMMANDS["set_current"]["parameters"]["amps"]
    assert amps["min"] == 6
    assert amps["max"] == 48
    assert amps["unit"] == "A"
    description = amps["description"].lower()
    assert "clamped" in description
    assert "installation" in description
    assert "device" in description
