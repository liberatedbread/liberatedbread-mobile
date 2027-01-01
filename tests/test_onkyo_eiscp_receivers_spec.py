"""Build eISCP packets and compare them with the spec."""

import pathlib
import struct

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/onkyo-eiscp-receivers.yaml"
    ).read_text()
)


def packet(text):
    data = text.encode() + b"\r"
    return struct.pack(">4sIIB3x", b"ISCP", 16, len(data), 1) + data


def test_packets():
    examples = SPEC["protocol_details"]["examples"]
    assert packet("!1PWR01") == bytes.fromhex(examples["power_on"])
    assert packet("!1MVLQSTN") == bytes.fromhex(examples["ask_volume"])
    probe = SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"]
    assert packet("!xECNQSTN") == bytes.fromhex(probe)
