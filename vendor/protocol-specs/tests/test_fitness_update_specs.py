"""Firmware update messages for Nautilus/Schwinn consoles and Echelon machines."""

import struct
from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"


def load(name):
    return yaml.safe_load((DEVICES / f"{name}.yaml").read_text(encoding="utf-8"))


def nautilus_frame(command: int, data: bytes = b"") -> bytes:
    frame = bytearray([5 + len(data), 0, 0, 0, command]) + data
    frame[2] = -sum(frame) & 0xFF
    return bytes(frame)


def test_nautilus_vectors_follow_the_stated_frame():
    details = load("nautilus-schwinn-consoles")["protocol_details"]["firmware_update"]
    for vector in details["vectors"]:
        assert vector["command"] in details["commands"]
        frame = nautilus_frame(vector["command"], bytes.fromhex(vector["data_hex"]))
        assert frame.hex() == vector["frame_hex"]


def test_nautilus_update_commands_follow_the_stated_frame():
    spec = load("nautilus-schwinn-consoles")
    service = next(s for s in spec["services"] if s["uuid"].startswith("05da75e0"))
    commands = service["characteristics"][0]["commands"]
    assert set(commands) == {"console_info", "begin_update", "cancel_update"}
    for command in commands.values():
        assert bytes(command["value"]) == nautilus_frame(command["value"][4])


def test_echelon_update_vectors_follow_the_stated_layout():
    erase, write = load("echelon-connect")["protocol_details"]["firmware_update"]["vectors"]
    assert (b"\x03\x07\x00" + struct.pack("<I", erase["address"])).hex() == erase["frame_hex"]
    data = bytes.fromhex(write["data_hex"])
    header = b"\x05\x09\x00" + struct.pack("<IH", write["address"], len(data))
    assert (header + data).hex() == write["frame_hex"]
