"""Check the published UDP 20002 packet against the spec's own header rules."""

import zlib
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load((ROOT / "device-specs/devices/tplink-archer-routers.yaml").read_text())


def test_mesh_packet_length_and_crc():
    packet = bytearray.fromhex(SPEC["protocol_details"]["tdp"]["test_vector"]["packet"])
    stated = int.from_bytes(packet[12:16], "big")
    assert packet[0] == 1
    assert int.from_bytes(packet[4:6], "big") == len(packet) - 16
    packet[12:16] = bytes.fromhex("5a6b7c8d")
    assert zlib.crc32(packet) == stated
