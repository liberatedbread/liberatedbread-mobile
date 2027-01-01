"""Position/angle scaling vectors for Rollease Acmeda Automate ARC motors.

Reproduces the scaling rules recorded in
device-specs/devices/rollease-acmeda-automate.yaml, standard library only.
"""

import struct


def position_to_u16(percent):
    return percent * 100


def u16_to_position(raw):
    return raw / 100


def angle_to_u16(degrees):
    return round(degrees * 10000 / 180)


def u16_to_angle(raw):
    return raw * 180 / 10000


def test_set_position_body_50_percent():
    # Attribute 4, value = percent * 100 as big-endian u16.
    raw = position_to_u16(50)  # 5000
    assert raw == 5000
    body = bytes([0x12, 0x04, 0x04, 0x02]) + struct.pack(">H", raw)
    assert body.hex() == "120404021388"


def test_position_round_trip():
    for pct in (0, 25, 100):
        assert u16_to_position(position_to_u16(pct)) == pct


def test_full_open_position():
    assert position_to_u16(100) == 10000


def test_angle_scaling():
    # degrees = u16 * 180 / 10000; 90 degrees -> 5000.
    assert angle_to_u16(90) == 5000
    assert u16_to_angle(5000) == 90
    assert angle_to_u16(180) == 10000


def plaintext(when, operation, body=b""):
    """Time (6 bytes), operation at offset 6, TLV body from offset 7."""
    year, month, day, hour, minute, second = when
    return bytes([year - 2000, month, day, hour, minute, second, operation]) + body


def wire_length(plain_len):
    """Value of the length field: IV plus ciphertext with PKCS7 padding."""
    return 16 + (plain_len // 16 + 1) * 16


def test_open_plaintext_layout():
    plain = plaintext((2026, 1, 2, 3, 4, 5), 0x11, bytes([0x12, 3, 2, 1, 1]))
    assert plain.hex() == "1a0102030405111203020101"
    assert plain[6] == 0x11
    assert wire_length(len(plain)) == 32


def test_bind_has_no_body():
    assert wire_length(len(plaintext((2026, 1, 2, 3, 4, 5), 0x01))) == 32
