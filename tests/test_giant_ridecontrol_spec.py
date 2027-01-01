"""Rebuild the RideControl frames from the spec's own keys and plain bytes."""

from __future__ import annotations

import re
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/giant-ridecontrol.yaml"


def _xtime(a: int) -> int:
    return ((a << 1) ^ 0x11B if a & 0x80 else a << 1) & 0xFF


def _mul(a: int, b: int) -> int:
    out = 0
    while b:
        out ^= a if b & 1 else 0
        a, b = _xtime(a), b >> 1
    return out


def _sbox() -> list[int]:
    box = []
    for x in range(256):
        inv = next((y for y in range(256) if _mul(x, y) == 1), 0)
        box.append(inv ^ 0x63 ^ _rot(inv, 1) ^ _rot(inv, 2) ^ _rot(inv, 3) ^ _rot(inv, 4))
    return box


def _rot(x: int, n: int) -> int:
    return ((x << n) | (x >> (8 - n))) & 0xFF


SBOX = _sbox()


def aes128(key: bytes, block: bytes) -> bytes:
    words = [list(key[i : i + 4]) for i in range(0, 16, 4)]
    rcon = 1
    for i in range(4, 44):
        t = words[i - 1]
        if i % 4 == 0:
            t = [SBOX[b] for b in t[1:] + t[:1]]
            t[0] ^= rcon
            rcon = _xtime(rcon)
        words.append([a ^ b for a, b in zip(words[i - 4], t, strict=True)])
    rounds = [sum(words[i : i + 4], []) for i in range(0, 44, 4)]
    s = [a ^ b for a, b in zip(block, rounds[0], strict=True)]
    for r in range(1, 11):
        s = [SBOX[s[(i + 4 * (i % 4)) % 16]] for i in range(16)]
        if r < 10:
            mixed = []
            for c in range(0, 16, 4):
                col = s[c : c + 4]
                for i in range(4):
                    a, b, d, e = (col[(i + j) % 4] for j in range(4))
                    mixed.append(_xtime(a) ^ _xtime(b) ^ b ^ d ^ e)
            s = mixed
        s = [a ^ b for a, b in zip(s, rounds[r], strict=True)]
    return bytes(s)


def xor(data: bytes) -> int:
    out = 0
    for b in data:
        out ^= b
    return out


def test_aes_transcription_reproduces_fips_197() -> None:
    key = bytes(range(16))
    block = bytes.fromhex("00112233445566778899aabbccddeeff")
    assert aes128(key, block).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"


def test_command_frames() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    keys = spec["protocol_details"]["encrypted_frame"]["keys"]
    checked = 0
    for cmd in spec["services"][0]["characteristics"][0]["commands"].values():
        frame = bytes(cmd["value"])
        assert xor(frame[:-1]) == frame[-1]
        m = re.search(r"Plain bytes: ([0-9a-f ]+), key (\d+)", cmd["description"])
        if m is None:
            continue
        plain = bytes.fromhex(m[1]).ljust(16, b"\0")
        body = b"\xfb\x21" + aes128(bytes.fromhex(keys[m[2]]), plain) + bytes([int(m[2])])
        assert frame[:-1] == body
        checked += 1
    assert checked > 15
