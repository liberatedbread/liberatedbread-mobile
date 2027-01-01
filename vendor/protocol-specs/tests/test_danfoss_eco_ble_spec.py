"""Check the Danfoss Eco cipher vectors against a stdlib XXTEA transcription.

The key is invented. Value words are big-endian, key words little-endian.
"""

import struct
from pathlib import Path

import yaml

SPEC = Path(__file__).parent.parent / "device-specs/devices/danfoss-eco-ble.yaml"
MASK = 0xFFFFFFFF
DELTA = 0x9E3779B9


def _xxtea_encrypt(v: list[int], k: list[int]) -> list[int]:
    v = list(v)
    n = len(v)
    total = 0
    z = v[-1]
    for _ in range(6 + 52 // n):
        total = (total + DELTA) & MASK
        e = (total >> 2) & 3
        for p in range(n):
            y = v[(p + 1) % n]
            mix = ((z >> 5 ^ y << 2) + (y >> 3 ^ z << 4)) ^ ((total ^ y) + (k[(p & 3) ^ e] ^ z))
            z = v[p] = (v[p] + mix) & MASK
    return v


def _encrypt(plain: bytes, key: bytes) -> bytes:
    size = max(8, -(-len(plain) // 4) * 4)
    words = struct.unpack(f">{size // 4}I", plain.ljust(size, b"\0"))
    out = _xxtea_encrypt(list(words), list(struct.unpack("<4I", key)))
    return struct.pack(f">{len(out)}I", *out)


def test_cipher_vectors():
    spec = yaml.safe_load(SPEC.read_text())
    cipher = spec["protocol_details"]["xxtea_envelope"]
    assert cipher["test_vectors"]
    for vector in cipher["test_vectors"]:
        key = bytes.fromhex(vector["key"])
        assert _encrypt(bytes.fromhex(vector["plaintext"]), key).hex() == vector["ciphertext"]


def test_bootloader_token_vector():
    spec = yaml.safe_load(SPEC.read_text())
    token = spec["protocol_details"]["bootloader_token"]["test_vector"]
    key = bytes.fromhex(token["key"])
    words = list(struct.unpack("<4I", key))
    assert struct.pack(">4I", *_xxtea_encrypt(words, words)).hex() == token["token"]
