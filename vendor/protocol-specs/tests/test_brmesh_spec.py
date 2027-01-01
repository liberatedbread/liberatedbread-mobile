"""Rebuild the BRmesh advertisement packets from the rules and compare the vectors."""

import pathlib

import pytest
import yaml

DETAILS = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/brmesh.yaml").read_text()
)["protocol_details"]
FIXED_KEY = bytes.fromhex("5e367bc4")


def reverse_bits(value, width=8):
    return int(f"{value:0{width}b}"[::-1], 2)


def whitening(channel, count):
    state = [1] + [(channel >> i) & 1 for i in range(5, -1, -1)]
    out = bytearray()
    for _ in range(count):
        byte = 0
        for i in range(8):
            bit = state[6]
            byte |= bit << i
            state = [bit] + state[:6]
            state[4] ^= bit
        out.append(byte)
    return bytes(out)


def crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return ~reverse_bits(crc, 16) & 0xFFFF


@pytest.mark.parametrize("vector", DETAILS["test_vectors"], ids=lambda v: v["name"])
def test_packet_vector(vector):
    key = bytes.fromhex(vector["key"]) if vector["key"] else None
    command = bytes.fromhex(vector["command"])
    head = [vector["type_byte"], vector["sequence"], key[3] if key else 0xFF]
    head.append((sum(head) + sum(command)) & 0xFF)
    body = bytes(a ^ b for a, b in zip(head, FIXED_KEY, strict=True))
    body += bytes(c ^ (key or FIXED_KEY)[i % 4] for i, c in enumerate(command))
    assert body == bytes.fromhex(vector["body"])

    address = bytes.fromhex("c3c2c1")
    raw = bytes(reverse_bits(b) for b in b"\x71\x0f\x55" + address) + body
    raw += crc16(address + bytes(reverse_bits(b) for b in body)).to_bytes(2, "little")
    mask = whitening(37, 15 + len(raw))[15:]
    assert mask.hex(" ") in DETAILS["radio_packet"]["whitening"]
    assert bytes(a ^ b for a, b in zip(raw, mask, strict=True)) == bytes.fromhex(vector["packet"])
