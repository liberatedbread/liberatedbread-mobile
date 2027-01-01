"""Rebuild the Starlink gRPC request bytes from the spec's command numbers."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
DETAILS = yaml.safe_load((ROOT / "device-specs/devices/starlink-dish.yaml").read_text())["protocol_details"]
REQUESTS = {row["name"]: row for row in DETAILS["requests"]["table"]}


def varint(value: int) -> bytes:
    out = bytearray()
    while value > 0x7F:
        out.append(value & 0x7F | 0x80)
        value >>= 7
    out.append(value)
    return bytes(out)


def frame(name: str, **values: int) -> str:
    row = REQUESTS[name]
    body = b"".join(varint(row["fields"][key] << 3) + varint(value) for key, value in values.items())
    message = varint(row["number"] << 3 | 2) + varint(len(body)) + body
    return (b"\x00" + len(message).to_bytes(4, "big") + message).hex()


def test_examples_follow_from_the_command_table():
    examples = DETAILS["examples"]
    assert examples["get_status"] == frame("get_status")
    assert examples["stow"] == frame("dish_stow")
    assert examples["unstow"] == frame("dish_stow", unstow=1)
    assert examples["sleep_2300_for_8h"] == frame(
        "dish_power_save", start_minutes=23 * 60, duration_minutes=8 * 60, enable=1
    )
