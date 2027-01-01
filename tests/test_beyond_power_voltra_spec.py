"""Check the Beyond Power VOLTRA I spec's own 0x55-frame test vector.

The spec documents a 0x55 frame guarded by two custom CRCs: a CRC-8 header over
the first three bytes, and a CRC-16 trailer (little-endian) over the whole frame
except the last two bytes. Both use reflected input/output; the spec states them
as logical init values (CRC-8 init 0xEE, CRC-16 init 0x496C), which the reflected
right-shift implementations below consume after reflecting the init.

This transcribes both CRCs with the standard library only and asserts the spec's
own target-load (5 lb) vector, so the frame_hex in the YAML cannot drift from the
CRC parameters the YAML claims. No device is contacted.
"""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs" / "devices" / "beyond-power-voltra.yaml"


def _reflect(value: int, width: int) -> int:
    out = 0
    for i in range(width):
        if value & (1 << i):
            out |= 1 << (width - 1 - i)
    return out


def crc8_header(data: bytes, poly: int = 0x31, init: int = 0xEE) -> int:
    """CRC-8, reflected in and out. `init` is the logical (unreflected) init."""
    rpoly = _reflect(poly, 8)
    crc = _reflect(init, 8)
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ rpoly if crc & 1 else crc >> 1
    return crc & 0xFF


def crc16_trailer(data: bytes, poly: int = 0x1021, init: int = 0x496C) -> int:
    """CRC-16, reflected in and out. `init` is the logical (unreflected) init."""
    rpoly = _reflect(poly, 16)
    crc = _reflect(init, 16)
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ rpoly if crc & 1 else crc >> 1
    return crc & 0xFFFF


def _vector() -> bytes:
    doc = yaml.safe_load(SPEC.read_text())
    frame_hex = doc["protocol_details"]["test_vector"]["frame_hex"]
    return bytes.fromhex(frame_hex)


def test_header_crc8_matches_spec_vector():
    frame = _vector()
    assert crc8_header(frame[0:3]) == frame[3]


def test_trailer_crc16_matches_spec_vector():
    frame = _vector()
    expected = frame[-2] | (frame[-1] << 8)  # little-endian trailer
    assert crc16_trailer(frame[:-2]) == expected


def test_vector_declares_a_5lb_base_weight_write():
    # command 0x11 (param write), payload 01 00, param 0x3E86 (little-endian
    # 86 3E), value 5 lb (little-endian 05 00).
    frame = _vector()
    assert frame[10] == 0x11
    assert frame[11:13] == bytes((0x01, 0x00))
    assert frame[13:15] == bytes((0x86, 0x3E))
    assert frame[15:17] == bytes((0x05, 0x00))


def test_bootstrap_frames_carry_valid_crcs():
    doc = yaml.safe_load(SPEC.read_text())
    lines = doc["protocol_details"]["bootstrap"]["frames_hex"]
    frames = [bytes.fromhex(line.split(": ")[1]) for line in lines if "omitted" not in line]
    assert len(frames) == 7
    for frame in frames:
        assert frame[1] == len(frame)
        assert crc8_header(frame[0:3]) == frame[3]
        assert crc16_trailer(frame[:-2]) == int.from_bytes(frame[-2:], "little")
