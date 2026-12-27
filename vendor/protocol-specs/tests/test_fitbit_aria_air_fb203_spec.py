"""Independent standard-library AES-CCM checks for synthetic FB203 vectors.

AES-128 and CCM are transcribed from FIPS 197 and the algorithm parameters in
``device-specs/devices/fitbit-aria-air-fb203.yaml``. This file imports neither
project/community decoder code nor third-party cryptography. PyYAML only loads
the document; every cryptographic operation is implemented below with stdlib.
"""

from __future__ import annotations

import hmac
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/fitbit-aria-air-fb203.yaml").read_text(encoding="utf-8")
)
VECTORS = SPEC["protocol_details"]["test_vectors"]
KEY = bytes.fromhex(VECTORS["key_hex"])


class AuthenticationError(ValueError):
    """Wrong framing/key or failed CCM authentication."""


SBOX = (
    0x63, 0x7C, 0x77, 0x7B, 0xF2, 0x6B, 0x6F, 0xC5, 0x30, 0x01, 0x67, 0x2B, 0xFE, 0xD7, 0xAB, 0x76,
    0xCA, 0x82, 0xC9, 0x7D, 0xFA, 0x59, 0x47, 0xF0, 0xAD, 0xD4, 0xA2, 0xAF, 0x9C, 0xA4, 0x72, 0xC0,
    0xB7, 0xFD, 0x93, 0x26, 0x36, 0x3F, 0xF7, 0xCC, 0x34, 0xA5, 0xE5, 0xF1, 0x71, 0xD8, 0x31, 0x15,
    0x04, 0xC7, 0x23, 0xC3, 0x18, 0x96, 0x05, 0x9A, 0x07, 0x12, 0x80, 0xE2, 0xEB, 0x27, 0xB2, 0x75,
    0x09, 0x83, 0x2C, 0x1A, 0x1B, 0x6E, 0x5A, 0xA0, 0x52, 0x3B, 0xD6, 0xB3, 0x29, 0xE3, 0x2F, 0x84,
    0x53, 0xD1, 0x00, 0xED, 0x20, 0xFC, 0xB1, 0x5B, 0x6A, 0xCB, 0xBE, 0x39, 0x4A, 0x4C, 0x58, 0xCF,
    0xD0, 0xEF, 0xAA, 0xFB, 0x43, 0x4D, 0x33, 0x85, 0x45, 0xF9, 0x02, 0x7F, 0x50, 0x3C, 0x9F, 0xA8,
    0x51, 0xA3, 0x40, 0x8F, 0x92, 0x9D, 0x38, 0xF5, 0xBC, 0xB6, 0xDA, 0x21, 0x10, 0xFF, 0xF3, 0xD2,
    0xCD, 0x0C, 0x13, 0xEC, 0x5F, 0x97, 0x44, 0x17, 0xC4, 0xA7, 0x7E, 0x3D, 0x64, 0x5D, 0x19, 0x73,
    0x60, 0x81, 0x4F, 0xDC, 0x22, 0x2A, 0x90, 0x88, 0x46, 0xEE, 0xB8, 0x14, 0xDE, 0x5E, 0x0B, 0xDB,
    0xE0, 0x32, 0x3A, 0x0A, 0x49, 0x06, 0x24, 0x5C, 0xC2, 0xD3, 0xAC, 0x62, 0x91, 0x95, 0xE4, 0x79,
    0xE7, 0xC8, 0x37, 0x6D, 0x8D, 0xD5, 0x4E, 0xA9, 0x6C, 0x56, 0xF4, 0xEA, 0x65, 0x7A, 0xAE, 0x08,
    0xBA, 0x78, 0x25, 0x2E, 0x1C, 0xA6, 0xB4, 0xC6, 0xE8, 0xDD, 0x74, 0x1F, 0x4B, 0xBD, 0x8B, 0x8A,
    0x70, 0x3E, 0xB5, 0x66, 0x48, 0x03, 0xF6, 0x0E, 0x61, 0x35, 0x57, 0xB9, 0x86, 0xC1, 0x1D, 0x9E,
    0xE1, 0xF8, 0x98, 0x11, 0x69, 0xD9, 0x8E, 0x94, 0x9B, 0x1E, 0x87, 0xE9, 0xCE, 0x55, 0x28, 0xDF,
    0x8C, 0xA1, 0x89, 0x0D, 0xBF, 0xE6, 0x42, 0x68, 0x41, 0x99, 0x2D, 0x0F, 0xB0, 0x54, 0xBB, 0x16,
)
RCON = (0, 1, 2, 4, 8, 16, 32, 64, 128, 27, 54)


def expand_aes128_key(key: bytes) -> list[bytes]:
    if len(key) != 16:
        raise AuthenticationError("AES-128 key must be exactly 16 bytes")
    words = [list(key[index : index + 4]) for index in range(0, 16, 4)]
    for index in range(4, 44):
        temp = words[index - 1][:]
        if index % 4 == 0:
            temp = temp[1:] + temp[:1]
            temp = [SBOX[byte] for byte in temp]
            temp[0] ^= RCON[index // 4]
        words.append([left ^ right for left, right in zip(words[index - 4], temp, strict=True)])
    return [bytes(sum(words[index : index + 4], [])) for index in range(0, 44, 4)]


def xtime(value: int) -> int:
    return ((value << 1) ^ (0x11B if value & 0x80 else 0)) & 0xFF


def aes_encrypt_block(round_keys: list[bytes], block: bytes) -> bytes:
    if len(block) != 16:
        raise ValueError("AES block must be 16 bytes")
    state = [byte ^ key_byte for byte, key_byte in zip(block, round_keys[0], strict=True)]
    for round_number in range(1, 11):
        state = [SBOX[byte] for byte in state]
        previous = state[:]
        for row in range(1, 4):
            for column in range(4):
                state[row + 4 * column] = previous[row + 4 * ((column + row) % 4)]
        if round_number != 10:
            for column in range(4):
                offset = 4 * column
                a0, a1, a2, a3 = state[offset : offset + 4]
                state[offset : offset + 4] = [
                    xtime(a0) ^ xtime(a1) ^ a1 ^ a2 ^ a3,
                    a0 ^ xtime(a1) ^ xtime(a2) ^ a2 ^ a3,
                    a0 ^ a1 ^ xtime(a2) ^ xtime(a3) ^ a3,
                    xtime(a0) ^ a0 ^ a1 ^ a2 ^ xtime(a3),
                ]
        state = [byte ^ key_byte for byte, key_byte in zip(state, round_keys[round_number], strict=True)]
    return bytes(state)


def counter_block(nonce: bytes, counter: int) -> bytes:
    if len(nonce) != 8:
        raise AuthenticationError("CCM nonce must be eight bytes")
    return b"\x06" + nonce + counter.to_bytes(7, "big")


def cbc_mac(round_keys: list[bytes], nonce: bytes, plaintext: bytes) -> bytes:
    if len(plaintext) != 3:
        raise AuthenticationError("weigh-in plaintext must be three bytes")
    b0 = b"\x1e" + nonce + len(plaintext).to_bytes(7, "big")
    message = b0 + plaintext
    message += bytes(-len(message) % 16)
    chaining = bytes(16)
    for offset in range(0, len(message), 16):
        block = bytes(left ^ right for left, right in zip(chaining, message[offset : offset + 16], strict=True))
        chaining = aes_encrypt_block(round_keys, block)
    return chaining


def seal_packet(key: bytes, nonce: bytes, plaintext: bytes) -> bytes:
    round_keys = expand_aes128_key(key)
    if len(nonce) != 8 or len(plaintext) != 3:
        raise AuthenticationError("nonce and plaintext must be 8 and 3 bytes")
    mac = cbc_mac(round_keys, nonce, plaintext)
    tag_mask = aes_encrypt_block(round_keys, counter_block(nonce, 0))
    tag = bytes(left ^ right for left, right in zip(mac[:8], tag_mask[:8], strict=True))
    stream = aes_encrypt_block(round_keys, counter_block(nonce, 1))
    ciphertext = bytes(left ^ right for left, right in zip(plaintext, stream[:3], strict=True))
    return nonce + tag + ciphertext


def decode_packet(key: bytes, packet: bytes) -> dict:
    round_keys = expand_aes128_key(key)
    if len(packet) != 19:
        raise AuthenticationError("weigh-in packet must be exactly 19 bytes")
    nonce, tag, ciphertext = packet[:8], packet[8:16], packet[16:]
    stream = aes_encrypt_block(round_keys, counter_block(nonce, 1))
    plaintext = bytes(left ^ right for left, right in zip(ciphertext, stream[:3], strict=True))
    mac = cbc_mac(round_keys, nonce, plaintext)
    tag_mask = aes_encrypt_block(round_keys, counter_block(nonce, 0))
    expected_tag = bytes(left ^ right for left, right in zip(mac[:8], tag_mask[:8], strict=True))
    if not hmac.compare_digest(tag, expected_tag):
        raise AuthenticationError("CCM authentication failed")
    return {
        "unit_flag": plaintext[0],
        "weight_hundredths": int.from_bytes(plaintext[1:], "little"),
        "decoded_value": int.from_bytes(plaintext[1:], "little") / 100,
        "plaintext_hex": " ".join(f"{byte:02x}" for byte in plaintext),
    }


def test_aes128_fips197_known_answer() -> None:
    key = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
    plaintext = bytes.fromhex("00112233445566778899aabbccddeeff")
    expected = bytes.fromhex("69c4e0d86a7b0430d8cdb78070b4c55a")
    assert aes_encrypt_block(expand_aes128_key(key), plaintext) == expected


def test_ccm_b0_and_counter_layout() -> None:
    nonce = bytes.fromhex(VECTORS["vectors"][0]["nonce_hex"])
    round_keys = expand_aes128_key(KEY)
    assert cbc_mac(round_keys, nonce, b"\x01\x8f\x19")
    assert counter_block(nonce, 0) == nonce.join((b"\x06", b"\x00" * 7))
    assert counter_block(nonce, 1).endswith(b"\x00" * 6 + b"\x01")


@pytest.mark.parametrize("vector", VECTORS["vectors"], ids=lambda vector: vector["name"])
def test_spec_vectors_exact_encode_decode(vector: dict) -> None:
    nonce = bytes.fromhex(vector["nonce_hex"])
    plaintext = bytes.fromhex(vector["plaintext_hex"])
    packet = bytes.fromhex(vector["packet_hex"])
    assert seal_packet(KEY, nonce, plaintext) == packet
    assert packet[16:] == bytes.fromhex(vector["ciphertext_hex"])
    assert packet[8:16] == bytes.fromhex(vector["tag_hex"])
    decoded = decode_packet(KEY, packet)
    assert decoded == {
        "unit_flag": vector["unit_flag"],
        "weight_hundredths": vector["weight_hundredths"],
        "decoded_value": vector["decoded_value"],
        "plaintext_hex": vector["plaintext_hex"],
    }


def test_every_wire_region_tamper_is_rejected() -> None:
    packet = bytes.fromhex(VECTORS["vectors"][0]["packet_hex"])
    for index in range(19):
        altered = bytearray(packet)
        altered[index] ^= 1
        with pytest.raises(AuthenticationError, match="authentication"):
            decode_packet(KEY, bytes(altered))


def test_wrong_key_is_rejected() -> None:
    wrong_key = bytearray(KEY)
    wrong_key[0] ^= 1
    packet = bytes.fromhex(VECTORS["vectors"][0]["packet_hex"])
    with pytest.raises(AuthenticationError, match="authentication"):
        decode_packet(bytes(wrong_key), packet)


@pytest.mark.parametrize("length", [0, 1, 18, 20, 40])
def test_wrong_packet_lengths_are_rejected(length: int) -> None:
    with pytest.raises(AuthenticationError, match="19 bytes"):
        decode_packet(KEY, bytes(length))


@pytest.mark.parametrize("length", [0, 15, 17, 32])
def test_wrong_key_lengths_are_rejected(length: int) -> None:
    packet = bytes.fromhex(VECTORS["vectors"][0]["packet_hex"])
    with pytest.raises(AuthenticationError, match="16 bytes"):
        decode_packet(bytes(length), packet)


def test_hundredths_boundaries() -> None:
    nonce = bytes.fromhex(VECTORS["vectors"][0]["nonce_hex"])
    for weight in (0, 1, 65535):
        packet = seal_packet(KEY, nonce, b"\x01" + weight.to_bytes(2, "little"))
        decoded = decode_packet(KEY, packet)
        assert decoded["weight_hundredths"] == weight
        assert decoded["decoded_value"] == weight / 100


def test_scope_identity_cccd_and_no_generic_weight_entity() -> None:
    device = SPEC["device"]
    assert device["integration"] == "identify_only"
    assert device["identification"]["local_names"] == ["Aria Air"]
    assert "service_uuids" not in device["identification"]
    assert "FB202" in device["notes"] and "unsupported" in device["notes"]
    subscription = SPEC["protocol_details"]["subscription"]
    assert subscription["cccd_write_hex"] == "01 00"
    assert subscription["prohibited_generic_cccd_hex"] == "02 00"
    assert subscription["standard_weight_measurement_present"] is False
    assert "entities" not in SPEC
