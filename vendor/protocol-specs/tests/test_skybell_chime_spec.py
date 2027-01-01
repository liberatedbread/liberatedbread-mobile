"""SkyBell Chime's search message: OpenSSL key derivation, AES-256-CBC and the UDP wrapper."""

import base64
import hashlib
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs" / "devices" / "skybell-chime.yaml").read_text(encoding="utf-8")
)
SEARCH = SPEC["protocol_details"]["search"]
VECTORS = SPEC["protocol_details"]["test_vectors"]


def double(value: int) -> int:
    return (value << 1 ^ (0x11B if value & 0x80 else 0)) & 0xFF


def make_sbox() -> list[int]:
    box, p, q = [0x63] * 256, 1, 1
    while True:
        p ^= double(p)
        for shift in (1, 2, 4):
            q ^= q << shift & 0xFF
        q ^= 0x09 if q & 0x80 else 0
        turned = q
        for shift in range(1, 5):
            turned ^= (q << shift | q >> 8 - shift) & 0xFF
        box[p] = turned ^ 0x63
        if p == 1:
            return box


SBOX = make_sbox()


def aes256_block(key: bytes, block: bytes) -> bytes:
    words, rcon = [key[i : i + 4] for i in range(0, 32, 4)], 1
    for i in range(8, 60):
        word = words[-1]
        if i % 8 == 0:
            word = bytes(SBOX[b] for b in word[1:] + word[:1])
            word, rcon = bytes([word[0] ^ rcon]) + word[1:], double(rcon)
        elif i % 8 == 4:
            word = bytes(SBOX[b] for b in word)
        words.append(bytes(a ^ b for a, b in zip(words[i - 8], word, strict=True)))
    keys = [b"".join(words[i : i + 4]) for i in range(0, 60, 4)]
    state = bytes(a ^ b for a, b in zip(block, keys[0], strict=True))
    for number, round_key in enumerate(keys[1:], 1):
        state = bytes(SBOX[state[(i + 4 * (i % 4)) % 16]] for i in range(16))
        if number < 14:
            mixed = b""
            for c in (state[i : i + 4] for i in range(0, 16, 4)):
                total = c[0] ^ c[1] ^ c[2] ^ c[3]
                mixed += bytes(c[i] ^ total ^ double(c[i] ^ c[(i + 1) % 4]) for i in range(4))
            state = mixed
        state = bytes(a ^ b for a, b in zip(state, round_key, strict=True))
    return state


def encrypt(plain: bytes, salt: bytes) -> bytes:
    """One block is enough for the short messages in the spec."""
    material, digest = b"", b""
    while len(material) < 48:
        digest = hashlib.md5(digest + SEARCH["encryption"]["passphrase"].encode() + salt).digest()
        material += digest
    padded = plain + bytes([16 - len(plain)]) * (16 - len(plain))
    block = bytes(a ^ b for a, b in zip(padded, material[32:48], strict=True))
    return b"Salted__" + salt + aes256_block(material[:32], block)


def test_the_apps_three_messages():
    for vector in VECTORS:
        expected = base64.b64decode(vector["encrypted"])
        assert encrypt(bytes.fromhex(vector["plain"]), expected[8:16]) == expected


def test_search_packet_wraps_the_first_message():
    text = VECTORS[0]["encrypted"].encode() + b"\n"
    method = next(m for m in SPEC["device"]["discovery"]["methods"] if m["type"] == "udp_broadcast")
    assert bytes.fromhex(method["udp_broadcast"]["probe_hex"]) == len(text).to_bytes(4, "little") + text
