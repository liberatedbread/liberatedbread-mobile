"""Swimmo: the firmware page checksum and the swim record layout."""

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "swimmo-watch.yaml"
    ).read_text(encoding="utf-8")
)


def page_crc(page):
    """CRC-32/MPEG-2 over little-endian 32-bit words."""
    crc = 0xFFFFFFFF
    for i in range(0, len(page), 4):
        for byte in reversed(page[i : i + 4]):
            crc ^= byte << 24
            for _ in range(8):
                crc = ((crc << 1) ^ 0x04C11DB7 if crc & 0x80000000 else crc << 1) & 0xFFFFFFFF
    return crc


def test_page_checksum_vectors():
    vectors = SPEC["protocol_details"]["firmware"]["checksum_vectors"]
    for page, expected in vectors.items():
        assert page_crc(bytes.fromhex(page)) == int(expected, 16)


def test_swim_record_vector():
    layout = SPEC["protocol_details"]["swim_record"]
    record = bytes.fromhex(layout["test_vector"]["record"])
    head, lap = layout["header"]["length"], layout["lap"]["length"]
    assert list(record[:5]) == [30, 15, 10, 14, 3]
    assert struct.unpack_from("<Hh", record, 5) == (2024, 60)
    laps = struct.unpack_from("<H", record, 12)[0]
    assert laps == 2
    assert len(record) == head + lap * laps
    numbers = [struct.unpack_from("<H", record, head + lap * i)[0] for i in range(laps)]
    assert numbers == [1, 0x8002]
