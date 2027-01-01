"""Rebuild PS4 Second Screen packets from the spec's message table."""

import struct
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load((ROOT / "device-specs/devices/sony-ps4-second-screen.yaml").read_text())
DETAILS = SPEC["protocol_details"]
CLIENT = {row["name"]: row for row in DETAILS["messages"] if row["from"] == "client"}


def packet(name: str, body: bytes = b"") -> str:
    row = CLIENT[name]
    assert row["size"] == 8 + len(body)
    return (struct.pack("<II", row["size"], row["type"]) + body).hex()


def test_examples_match_the_message_table():
    examples = DETAILS["plaintext_examples"]
    keys = DETAILS["remote_keys"]
    assert examples["hello"] == packet("hello", struct.pack("<I", 0x00020000) + bytes(16))
    assert examples["press_up"] == packet("remote control", struct.pack("<II", keys["up"], 0))
    assert examples["open_remote"] == packet("remote control", struct.pack("<II", keys["open_remote"], 0))
    assert examples["standby"] == packet("standby")
    assert examples["start_title_CUSA00000"] == packet("start title", b"CUSA00000".ljust(16, b"\0"))


def test_search_probe_is_two_lines_ending_in_line_feeds():
    probe = bytes.fromhex(SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"])
    assert probe == b"SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00020020\n"
