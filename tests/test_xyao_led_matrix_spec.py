"""Check XYAO LED frames against the documented layout."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "xyao-led-matrix.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
TYPES = DETAILS["command_types"]
COMMANDS = SPEC["services"][0]["characteristics"][0]["commands"]


def frame(command_type: int, sequence: int, parameters: bytes) -> bytes:
    total = 11 + len(parameters)
    return (
        bytes.fromhex("99aa002eff88")
        + total.to_bytes(2, "little")
        + command_type.to_bytes(2, "little")
        + bytes([sequence])
        + parameters
    )


def test_fixed_commands_follow_the_frame_layout():
    assert bytes(COMMANDS["power_on"]["value"]) == frame(TYPES["power"], 1, b"\x01\x01\x01")
    assert bytes(COMMANDS["power_off"]["value"]) == frame(TYPES["power"], 1, b"\x02\x01\x01")
    assert bytes(COMMANDS["clear"]["value"]) == frame(TYPES["clear"], 1, b"\x01\x01" + bytes(4))
    level = [30 if item == "{level}" else item for item in COMMANDS["set_brightness"]["template"]]
    assert bytes(level) == frame(TYPES["brightness"], 1, b"\x01\x1e")


def test_status_example():
    status = DETAILS["notifications"]["status"]
    raw = bytes.fromhex(status["example_hex"])
    assert raw.hex().startswith(status["prefix_hex"])
    assert raw[-1] == sum(raw[:-1]) & 0xFF
    values = {
        name: int.from_bytes(raw[f["offset"] : f["offset"] + f["length"]], "little")
        for name, f in status["fields"].items()
    }
    assert values == {"width": 64, "height": 16, "power": 1}


def test_shared_service_is_not_an_identifier_and_no_handshake_is_published():
    device = SPEC["device"]
    assert "service_uuids" not in device["identification"]
    for method in device["discovery"]["methods"]:
        assert "service_uuids" not in method["ble"]
    # A working handshake is somebody's recording; the spec only describes it.
    assert "handshake" not in COMMANDS
    assert not any(key.endswith("_hex") for key in DETAILS["handshake"])
