"""Check the iPixel Color device-info and firmware-version reply examples."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "ipixel-color-led-panel.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]
COMMANDS = SPEC["services"][0]["characteristics"][0]["commands"]


def read(reply: dict) -> dict:
    raw = bytes.fromhex(reply["example_hex"])
    assert int.from_bytes(raw[:2], "little") == len(raw)
    return {name: raw[field["offset"]] for name, field in reply["fields"].items()}


def test_device_info_reply():
    reply = DETAILS["device_info_reply"]
    values = read(reply)
    expected = reply["expected"]
    assert values["device_type"] == expected["device_type"]
    assert values["password_flag"] == expected["password_flag"]
    sizes = DETAILS["panel_sizes"]["by_device_type"]
    assert sizes[values["device_type"]] == expected["size"]


def test_version_reply_is_a_separate_query():
    reply = DETAILS["version_reply"]
    request = bytes.fromhex(reply["request_hex"])
    assert COMMANDS["get_firmware_version"]["value"] == list(request)
    assert bytes.fromhex(reply["example_hex"])[2:4] == request[2:4]
    values = read(reply)
    assert f"{values['mcu_major']}.{values['mcu_minor']:02d}" == reply["expected"]["mcu"]
    assert f"{values['radio_major']}.{values['radio_minor']:02d}" == reply["expected"]["radio"]
