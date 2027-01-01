"""GoodWe request frames: the Modbus CRC and the AA55 sum."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/goodwe-inverter.yaml").read_text()
)


def _crc16(data: bytes) -> bytes:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc.to_bytes(2, "little")


def test_every_complete_request_carries_the_right_check_bytes():
    frames = {}
    for name, command in SPEC["commands"].items():
        text = command.get("example_body", command["body"])
        if "{" not in text:
            frames[name] = bytes.fromhex(text)
    for characteristic in SPEC["services"][0]["characteristics"]:
        for name, command in characteristic.get("commands", {}).items():
            assert bytes(command["value"]) == frames[name]
    assert len(frames) > 12
    for name, frame in frames.items():
        if frame.startswith(b"\xaa\x55"):
            assert frame[-2:] == (sum(frame[:-2]) & 0xFFFF).to_bytes(2, "big"), name
        else:
            assert frame[-2:] == _crc16(frame[:-2]), name


def test_requests_match_the_published_ones():
    bodies = {name: command["body"] for name, command in SPEC["commands"].items()}
    assert bodies["read_et_info"] == "F7 03 88 B8 00 21 3A C1"
    assert bodies["read_dt_runtime"] == "7F 03 75 94 00 49 D5 C2"
    assert bodies["read_es_runtime"] == "AA 55 C0 7F 01 06 00 02 45"
