"""Horizon 7.4 AT: the published frames carry the checksum the spec describes."""

import re
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).parents[1]
        / "device-specs/devices/horizon-fitness-equipment.yaml"
    ).read_text()
)
COMMANDS = SPEC["services"][0]["characteristics"][0]["commands"]


def _crc16(body):
    if not body:
        return 0
    crc = 0xFFFF
    for byte in body:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def _example(name):
    match = re.search(r"Example: ((?:[0-9a-f]{2} ?)+)", COMMANDS[name]["notes"])
    return bytes.fromhex(match.group(1))


def test_every_published_frame_has_a_valid_length_and_checksum():
    frames = [bytes(c["value"]) for c in COMMANDS.values() if "value" in c]
    frames += [_example(n) for n in ("start", "set_speed", "set_incline")]
    assert len(frames) == 7
    for frame in frames:
        assert frame[:2] == b"\x55\xaa"
        assert int.from_bytes(frame[6:8], "little") == len(frame) - 10
        assert int.from_bytes(frame[8:10], "little") == _crc16(frame[10:])


def _render(name, **values):
    out = bytearray()
    for item in COMMANDS[name]["template"]:
        out += bytes([item]) if isinstance(item, int) else values[item[1:-1]].to_bytes(2, "little")
    return bytes(out)


def test_templates_build_the_recorded_frames():
    assert _render("set_speed", count=0x14, crc=0x7431, speed=11) == _example("set_speed")
    assert _render("set_incline", count=0x1E, crc=0x116E, incline=25) == _example("set_incline")
    start = _render("start", count=0x13, crc=0x7B63, seconds=1800, speed=10, incline=20)
    assert start == _example("start")
