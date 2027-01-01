"""Rebuild the two plain Xbox SmartGlass packets from the spec's layout."""

import struct
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load((ROOT / "device-specs/devices/microsoft-xbox-smartglass.yaml").read_text())


def test_power_on_packet_wraps_the_live_id():
    power_on = SPEC["protocol_details"]["power_on"]
    live_id = power_on["example_live_id"].encode()
    text = struct.pack(">H", len(live_id)) + live_id + b"\0"
    assert (struct.pack(">HHH", 0xDD02, len(text), 0) + text).hex() == power_on["example"]


def test_discovery_probe_matches_its_layout():
    probe = bytes.fromhex(SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"])
    packet_type, length, version, flags, client, low, high = struct.unpack(">HHHIHHH", probe)
    assert (packet_type, length, version) == (0xDD00, len(probe) - 6, 0)
    assert (flags, client, low, high) == (0, 8, 0, 2)
