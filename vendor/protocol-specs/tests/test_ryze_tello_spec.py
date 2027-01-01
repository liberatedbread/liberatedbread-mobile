"""The Tello's binary frame: both checksums, against the spec's own takeoff vector."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs" / "devices" / "ryze-tello.yaml").read_text(encoding="utf-8")
)
BINARY = SPEC["protocol_details"]["binary"]
VECTORS = {v["name"]: bytes.fromhex(v["bytes"]) for v in SPEC["protocol_details"]["test_vectors"]}


def crc(data: bytes, start: int, reflected_polynomial: int) -> int:
    for byte in data:
        start ^= byte
        for _ in range(8):
            start = (start >> 1) ^ reflected_polynomial if start & 1 else start >> 1
    return start


def frame(kind: int, command: int, sequence: int, payload: bytes = b"") -> bytes:
    head = b"\xcc" + ((11 + len(payload)) << 3).to_bytes(2, "little")
    head += bytes([crc(head, BINARY["crc8"]["start"], 0x8C), kind])
    body = head + command.to_bytes(2, "little") + sequence.to_bytes(2, "little") + payload
    return body + crc(body, BINARY["crc16"]["start"], 0x8408).to_bytes(2, "little")


def test_takeoff_frame():
    takeoff = next(c for c in BINARY["commands"] if c["name"] == "take off")
    assert frame(takeoff["type"], takeoff["id"], 0x01E4) == VECTORS["binary takeoff, sequence 0x01e4"]


def test_connect_carries_the_video_port_low_byte_first():
    assert VECTORS["connect, video port 6038"] == b"conn_req:" + (6038).to_bytes(2, "little")
