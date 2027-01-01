"""Rebuild Broadlink RM4 packets from the spec's own words, standard steps only."""

from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load((ROOT / "device-specs/devices/broadlink-rm4.yaml").read_text())
DETAILS = SPEC["protocol_details"]


def checksum(data):
    return (0xBEAF + sum(data)) & 0xFFFF


MAC = bytes.fromhex("00005e005301")


def packet(command, sequence, payload, mac=MAC, kind=0x62BC):
    header = bytearray(0x38)
    header[0:8] = bytes.fromhex(DETAILS["envelope"]["header"][0]["value"])
    header[0x24:0x26] = kind.to_bytes(2, "little")
    header[0x26:0x28] = command.to_bytes(2, "little")
    header[0x28:0x2A] = sequence.to_bytes(2, "little")
    header[0x2A:0x30] = mac[::-1]
    header[0x34:0x36] = checksum(payload).to_bytes(2, "little")
    cipher = DETAILS["envelope"]["cipher"]
    aes = Cipher(
        algorithms.AES(bytes.fromhex(cipher["default_key"])),
        modes.CBC(bytes.fromhex(cipher["iv"])),
    ).encryptor()
    whole = header + aes.update(payload + bytes(-len(payload) % 16)) + aes.finalize()
    whole[0x20:0x22] = checksum(whole).to_bytes(2, "little")
    return bytes(whole)


def test_packets_match_the_published_vectors():
    vectors = DETAILS["test_vectors"]
    for name, command in (("pair_request", "pair"), ("learn_ir", "learn_ir")):
        vector = vectors[name]
        payload = bytes.fromhex(vector["payload"])
        assert payload == bytes.fromhex(SPEC["commands"][command]["body"])
        word = int(SPEC["commands"][command]["action"], 16)
        assert packet(word, vector["sequence"], payload).hex() == vector["packet"]


def test_probe_checksum():
    method = SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]
    probe = bytearray.fromhex(method["probe_hex"])
    stated = int.from_bytes(probe[0x20:0x22], "little")
    probe[0x20:0x22] = b"\0\0"
    assert len(probe) == 48 and probe[0x26] == 6
    assert checksum(probe) == stated
