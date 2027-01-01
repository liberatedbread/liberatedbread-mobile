"""Suunto USB: the two chained report checksums."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "suunto-watch.yaml"
    ).read_text(encoding="utf-8")
)


def crc16_ccitt_false(data, crc=0xFFFF):
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def test_report_checksums():
    report = bytes.fromhex(SPEC["protocol_details"]["usb"]["test_vector"]["report"])
    end = report[1]
    assert report[0] == 0x3F and report[2] == 0x5D
    assert end == 8 + report[3] and len(report) == end + 2
    header = crc16_ccitt_false(report[2:6])
    assert int.from_bytes(report[6:8], "little") == header
    assert int.from_bytes(report[end:], "little") == crc16_ccitt_false(report[8:end], header)
    command = int.from_bytes(report[8:10], "big")
    assert SPEC["protocol_details"]["usb"]["commands"][command].startswith("battery")
