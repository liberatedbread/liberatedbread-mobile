"""Check the encryption vector of the Eqiva lock spec with a plain AES-128."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/eqiva-bluetooth-smart-lock.yaml"


def _times_two(value: int) -> int:
    return ((value << 1) ^ (0x1B if value & 0x80 else 0)) & 0xFF


def _make_sbox() -> list[int]:
    sbox = [0x63] * 256
    p = q = 1
    while True:
        p ^= _times_two(p)
        for shift in (1, 2, 4):
            q ^= (q << shift) & 0xFF
        if q & 0x80:
            q ^= 0x09
        mixed = q
        for turn in range(1, 5):
            mixed ^= ((q << turn) | (q >> (8 - turn))) & 0xFF
        sbox[p] = mixed ^ 0x63
        if p == 1:
            return sbox


SBOX = _make_sbox()


def aes128(key: bytes, block: bytes) -> bytes:
    words = [key[i : i + 4] for i in range(0, 16, 4)]
    rcon = 1
    for i in range(4, 44):
        word = words[i - 1]
        if i % 4 == 0:
            word = bytes(SBOX[b] for b in word[1:] + word[:1])
            word = bytes([word[0] ^ rcon]) + word[1:]
            rcon = _times_two(rcon)
        words.append(bytes(a ^ b for a, b in zip(words[i - 4], word, strict=True)))
    keys = [b"".join(words[i : i + 4]) for i in range(0, 44, 4)]
    state = bytes(a ^ b for a, b in zip(block, keys[0], strict=True))
    for number in range(1, 11):
        state = bytes(SBOX[state[(i + 4 * (i % 4)) % 16]] for i in range(16))
        if number < 10:
            mixed = bytearray()
            for column in range(0, 16, 4):
                part = state[column : column + 4]
                every = part[0] ^ part[1] ^ part[2] ^ part[3]
                mixed += bytes(
                    part[i] ^ every ^ _times_two(part[i] ^ part[(i + 1) % 4]) for i in range(4)
                )
            state = bytes(mixed)
        state = bytes(a ^ b for a, b in zip(state, keys[number], strict=True))
    return state


def seal(key: bytes, message: int, data: bytes, random: bytes, counter: int) -> bytes:
    """Build an encrypted message: number, encrypted data, counter, check value."""
    length = 8 if len(data) <= 8 else 8 + 15 * -(-(len(data) - 8) // 15)
    data = data.ljust(length, b"\0")
    nonce = bytes([message]) + random + b"\0\0" + counter.to_bytes(2, "big")
    stream = b"".join(
        aes128(key, b"\x01" + nonce + n.to_bytes(2, "big"))
        for n in range(1, -(-len(data) // 16) + 1)
    )
    check = aes128(key, b"\x09" + nonce + len(data).to_bytes(2, "big"))
    for start in range(0, len(data), 16):
        block = data[start : start + 16].ljust(16, b"\0")
        check = aes128(key, bytes(a ^ b for a, b in zip(check, block, strict=True)))
    mask = aes128(key, b"\x01" + nonce + b"\0\0")
    return (
        bytes([message])
        + bytes(a ^ b for a, b in zip(data, stream, strict=False))
        + counter.to_bytes(2, "big")
        + bytes(a ^ b for a, b in zip(check[:4], mask, strict=False))
    )


def test_aes_matches_the_fips_197_example() -> None:
    key = bytes(range(16))
    block = bytes.fromhex("00112233445566778899aabbccddeeff")
    assert aes128(key, block).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"


def test_encrypted_command_vector() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    vector = spec["protocol_details"]["encryption"]["test_vector"]
    sent = seal(
        bytes.fromhex(vector["key"]),
        int(vector["message"], 16),
        bytes.fromhex(vector["data"]),
        bytes.fromhex(vector["receiver_random"]),
        vector["counter"],
    )
    assert sent.hex(" ") == vector["sent"]
