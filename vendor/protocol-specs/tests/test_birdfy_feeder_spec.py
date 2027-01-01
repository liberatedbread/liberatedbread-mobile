"""Both ways Birdfy cameras frame a setup message."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/birdfy-feeder.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name, key="example"):
    return bytes.fromhex(SPEC["payload_formats"][name][key])


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc << 1 ^ 7) & 0xFF if crc & 0x80 else crc << 1
    return crc


def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = crc >> 1 ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def test_frame_a():
    frame, message = example("FrameA"), example("Message")
    assert frame[9] == crc8(frame[:9]) | 0x80
    header = bytearray(frame[:8])
    for index in range(1, 8):
        if frame[8] >> (index - 1) & 1:
            header[index] &= 0x7F
    piece = frame[10:]
    assert int.from_bytes(header[2:4], "little") == 2 * len(message)
    assert header[6] == len(piece)
    assert header[7] == crc8(piece)
    pairs = zip(piece[:-1:2], piece[1::2], strict=True)
    text = bytes(low & 15 | (high & 15) << 4 for low, high in pairs)
    assert message.startswith(text)


def test_frame_a_confirmation():
    frame, confirmation = example("FrameA"), example("FrameA", "example_confirmation")
    assert confirmation[0] == 0xF8
    assert confirmation[1:9] == frame[1:9]
    assert confirmation[9] == crc8(confirmation[:9]) | 0x80


def test_frame_b():
    frame, message = example("FrameB"), example("Message")
    assert frame[2] == crc8(frame[:2] + b"\0" + frame[3:])
    assert len(frame) == 20
    assert int.from_bytes(frame[3:5], "little") == crc16(frame[5:7] + message)
    assert int.from_bytes(frame[5:7], "little") == len(message)
    assert message.startswith(frame[7:].rstrip(b"\0"))
    confirmation = example("FrameB", "example_confirmation")
    assert len(confirmation) == 20
    assert confirmation[:3] == bytes([0xF7, frame[1], frame[2]])
    assert confirmation[3] == crc8(confirmation[:3] + b"\0")
