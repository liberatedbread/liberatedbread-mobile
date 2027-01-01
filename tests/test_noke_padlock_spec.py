"""Nokē packet checksum and session-key derivation, transcribed from the spec.

The spec's protocol_details.envelope says a command packet is 0x7E, a length
byte, a command code, data, then a 1-byte checksum = the 8-bit sum of every
preceding byte. The session key is the byte-wise XOR of the lock's 4-byte random
and the app's 4-byte random, and for commands other than 1/2 it is added into
AES key bytes 5-8. Both are reproduced here with the standard library and
invented values (no real key).
"""


def checksum(prefix: list[int]) -> int:
    return sum(prefix) & 0xFF


def session_key(lock_random: bytes, app_random: bytes) -> bytes:
    return bytes(a ^ b for a, b in zip(lock_random, app_random, strict=True))


def mix_key(base_key: bytes, sk: bytes) -> bytes:
    k = bytearray(base_key)
    for i in range(4):
        k[i + 5] = (k[i + 5] + sk[i]) & 0xFF
    return bytes(k)


def test_get_battery_checksum():
    # 7E 04 08 -> checksum is the 8-bit sum of those three bytes
    frame = [0x7E, 0x04, 0x08]
    assert checksum(frame) == (0x7E + 0x04 + 0x08) & 0xFF == 0x8A


def test_session_key_is_xor():
    lock = bytes([0xDE, 0x64, 0xFB, 0xBA])
    app = bytes([0x01, 0x02, 0x03, 0x04])
    assert session_key(lock, app) == bytes([0xDF, 0x66, 0xF8, 0xBE])


def test_session_key_mixed_into_key_bytes_5_to_8():
    base = bytes(range(16))  # invented 16-byte key, not a real credential
    sk = bytes([0x10, 0x20, 0x30, 0x40])
    mixed = mix_key(base, sk)
    assert mixed[5:9] == bytes([(5 + 0x10) & 0xFF, (6 + 0x20) & 0xFF,
                                (7 + 0x30) & 0xFF, (8 + 0x40) & 0xFF])
    # everything outside 5-8 is untouched
    assert mixed[:5] == base[:5] and mixed[9:] == base[9:]
