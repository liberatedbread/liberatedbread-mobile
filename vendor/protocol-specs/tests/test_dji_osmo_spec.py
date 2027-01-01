"""DJI's remote frame: header and both checksums, against DJI's own example in the spec."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs" / "devices" / "dji-osmo.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def crc(data: bytes, start: int, reflected_polynomial: int) -> int:
    for byte in data:
        start ^= byte
        for _ in range(8):
            start = (start >> 1) ^ reflected_polynomial if start & 1 else start >> 1
    return start


def test_mode_frame():
    expected = bytes.fromhex(DETAILS["test_vectors"][0]["bytes"])
    mode = DETAILS["commands"]["mode"]
    data = bytes([mode["set"], mode["command"]]) + bytes.fromhex("000033ff 0a 01473936")
    head = b"\xaa" + (16 + len(data)).to_bytes(2, "little") + b"\x01\x00\x00\x00\x00" + (5).to_bytes(2, "little")
    head += crc(head, DETAILS["frame"]["crc16"]["start"], 0xA001).to_bytes(2, "little")
    body = head + data
    assert body + crc(body, DETAILS["frame"]["crc32"]["start"], 0xEDB88320).to_bytes(4, "little") == expected
