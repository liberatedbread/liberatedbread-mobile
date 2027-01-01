"""The length and CRC-8/MAXIM of A. O. Smith frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/aosmith-icomm.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def crc8_maxim(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0x8C if crc & 1 else crc >> 1
    return crc


def test_frames():
    assert crc8_maxim(b"123456789") == 0xA1
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    frames = [bytes(c["value"]) for c in commands.values() if "value" in c]
    for frame in [*frames, example("WriteValue"), example("ReadValues")]:
        assert frame[0] == 0xBD
        assert frame[2] == len(frame)
        assert frame[-1] == crc8_maxim(frame[:-1])
    assert example("WriteValue")[6] == 120


def test_newer_heat_pump_example_is_celsius_times_256():
    frame = bytes.fromhex(
        SPEC["protocol_details"]["newer_heat_pumps"]["example_set_120f"]
    )
    assert frame[2] == len(frame)
    assert frame[-1] == crc8_maxim(frame[:-1])
    assert int.from_bytes(frame[5:7], "big") == round((120 - 32) / 1.8 * 256)
