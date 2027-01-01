"""Balboa vectors: length byte and CRC-8 of every frame, and one status reply."""
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/balboa-spa.yaml").read_text()
)
DETAILS = SPEC["protocol_details"]


def crc8(data: bytes) -> int:
    crc = 0x02
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc ^ 0x02


def check(text: str) -> bytes:
    frame = bytes.fromhex(text)
    assert frame[0] == frame[-1] == 0x7E
    assert frame[1] == len(frame) - 2
    assert frame[-2] == crc8(frame[1:-2]), text
    return frame


def test_every_frame_is_well_formed():
    for command in SPEC["commands"].values():
        check(command["body"])
    for vector in DETAILS["test_vectors"]:
        check(vector["hex"])
    frames = DETAILS["set_temperature_frames"]
    for degrees, text in frames["fahrenheit"].items():
        assert check(text)[5] == int(degrees)
    for degrees, text in frames["celsius"].items():
        assert check(text)[5] == float(degrees) * 2


def test_status_vector_decodes():
    frame = check(DETAILS["test_vectors"][1]["hex"])
    fields = {
        f["name"]: f for f in SPEC["commands"]["read_status"]["response"]["format"]
    }
    assert frame[2:5].hex() == "ffaf13"
    assert frame[fields["water_temperature"]["offset"]] == 100
    assert frame[fields["target_temperature"]["offset"]] == 100
    assert frame[fields["clock_hour"]["offset"]] == 8
