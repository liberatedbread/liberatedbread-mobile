"""Lenovo hybrid watches: the two frame formats and their checksums."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/lenovo-hybrid-watches.yaml"))


def c007_sum(body: bytes) -> int:
    return sum(byte ^ index for index, byte in enumerate(body)) & 0xFF


def frames(start: int) -> list[bytes]:
    return [
        bytes(command["value"])
        for service in SPEC["services"]
        for char in service["characteristics"]
        for command in char.get("commands", {}).values()
        if command.get("value", [None])[0] == start
    ]


def test_c007_frames():
    battery = bytes.fromhex(SPEC["protocol_details"]["battery_example"]["reply"])
    rename = bytes.fromhex(SPEC["protocol_details"]["rename_example"].split(" sets")[0])
    set_time = bytes.fromhex(SPEC["payload_formats"]["Time"]["example"].split(" set ")[0])
    assert frames(0x23)
    for frame in [*frames(0x23), battery, rename, set_time]:
        assert frame[2] == len(frame) - 6, frame.hex(" ")
        assert c007_sum(frame[:-1]) == frame[-1], frame.hex(" ")


def test_c001_frames():
    assert frames(0x24)
    for frame in frames(0x24):
        assert frame[1] == len(frame) - 3
        assert sum(frame[3:-1]) & 0xFF == frame[-1], frame.hex(" ")
