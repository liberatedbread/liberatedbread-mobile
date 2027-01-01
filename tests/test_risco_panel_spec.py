"""Vectors of the risco-panel spec."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0

from pathlib import Path

SPEC = Path(__file__).parents[1] / "device-specs" / "devices" / "risco-panel.yaml"


def crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def test_panel_id_request_frame():
    body = b"01RID\x17"
    frame = b"\x02" + body + f"{crc16_modbus(body):04X}".encode() + b"\x03"
    assert frame.hex(" ") in " ".join(SPEC.read_text().split())


def test_camera_search_verifies_to_zero():
    packet = bytes.fromhex("574149300020" + "00" * 18 + "A89EB6CF" + "00" * 4)
    assert len(packet) == 32
    folded = 0
    for at in range(0, 32, 4):
        folded ^= int.from_bytes(packet[at : at + 4], "big")
    assert folded == 0xFFFFFFFF
    assert packet.hex(" ").upper() in " ".join(SPEC.read_text().split())
