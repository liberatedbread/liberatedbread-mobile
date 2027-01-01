"""The Hoymiles frame rule, its CRCs, and the key derivation for newer firmware."""

import hashlib
import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/hoymiles-dtu.yaml").read_text()
)


def _crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def test_frames_state_their_length_and_crc():
    assert _crc16_modbus(b"123456789") == 0x4B37
    examples = [
        (command["action"], command["example_body"])
        for command in SPEC["commands"].values()
        if "action" in command and "example_body" in command
    ]
    examples.append(("A2 11", SPEC["payload_formats"]["Frame"]["example"]))
    for action, text in examples:
        frame = bytes.fromhex(text)
        magic, tag, _sequence, crc, length = struct.unpack_from(">2s2sHHH", frame)
        start = 24 if tag[0] in (0xC3, 0xDB) else 10
        assert (magic, tag, length) == (b"HM", bytes.fromhex(action), len(frame))
        assert crc == _crc16_modbus(frame[start:])
        if start == 24:
            assert frame[10:12] == b"\x00\x0e"

    modbus = SPEC["protocol_details"]["dtu_plus_modbus"]["maker_examples"]
    for text in modbus.values():
        frame = bytes.fromhex(text)
        assert struct.unpack("<H", frame[-2:])[0] == _crc16_modbus(frame[:-2])


def test_encryption_vector():
    vector = SPEC["protocol_details"]["encryption"]["test_vector"]

    def thrice(data: bytes) -> bytes:
        for _ in range(3):
            data = hashlib.sha256(data).digest()
        return data

    seed = bytes.fromhex(vector["seed"])
    prefix = bytes.fromhex(vector["message_tag"])[::-1] + struct.pack("<H", vector["sequence"])
    assert prefix.hex() == vector["additional_data"]
    assert thrice(seed)[:16].hex() == vector["key"]
    assert thrice(prefix + seed)[-12:].hex() == vector["nonce"]
