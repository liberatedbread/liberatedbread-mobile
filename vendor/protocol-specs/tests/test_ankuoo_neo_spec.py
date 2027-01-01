"""Check the Ankuoo NEO packet vectors against the stated checksum and layout."""

import pathlib

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/ankuoo-neo.yaml").read_text()
)
VECTORS = SPEC["protocol_details"]["test_vectors"]


def checksum(data):
    return (0xBEAF + sum(data)) & 0xFFFF


def test_packets_carry_the_stated_checksum():
    for vector in VECTORS:
        packet = bytearray.fromhex(vector["bytes"])
        stored = int.from_bytes(packet[32:34], "little")
        packet[32:34] = b"\0\0"
        assert stored == checksum(packet), vector["name"]
    probe = SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"]
    assert bytes.fromhex(probe) == bytes.fromhex(VECTORS[0]["bytes"])


def test_command_packet_fields():
    vector = VECTORS[1]
    packet = bytes.fromhex(vector["bytes"])
    text = bytes.fromhex(vector["text"])
    assert text == bytes.fromhex(SPEC["commands"]["turn_on"]["body"])
    assert int.from_bytes(packet[36:38], "little") == 0x2717
    assert packet[38] == 0x6A
    assert int.from_bytes(packet[40:42], "little") == vector["count"]
    assert packet[42:48][::-1] == bytes.fromhex(vector["mac"].replace(":", ""))
    assert int.from_bytes(packet[52:54], "little") == checksum(text)
    assert len(packet) == 56 + len(text)
