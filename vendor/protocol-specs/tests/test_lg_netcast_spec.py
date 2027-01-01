"""Rebuild the two binary LG NetCast packets from the spec's field tables."""

import struct
import zlib
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
DETAILS = yaml.safe_load((ROOT / "device-specs/devices/lg-netcast.yaml").read_text())["protocol_details"]


def test_discovery_request_is_big_endian_and_skips_its_header_in_the_crc():
    packet = bytes.fromhex(DETAILS["app_discovery"]["example_request"])
    crc, version, length = struct.unpack_from(">IBI", packet)
    assert (version, length) == (1, len(packet) - 9)
    assert crc == zlib.crc32(packet[9:])
    assert packet[30 : 30 + struct.unpack_from(">I", packet, 26)[0]] == b"_lg_roap"
    assert packet[42:] == b"Android"


def test_pointer_packet_is_little_endian_and_zeroes_its_crc():
    example = DETAILS["fast_pointer"]["example"]
    body = struct.pack("<IHIii", example["session"], 2, 8, example["x"], example["y"])
    crc = zlib.crc32(bytes(4) + body)
    assert (struct.pack("<I", crc) + body).hex() == example["packet"]
