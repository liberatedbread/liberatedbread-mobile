"""The MA Touch frame: length, 16-bit sum and decimal temperatures."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/mitsubishi-ma-touch-ble.yaml").read_text(encoding="utf-8")
)


def commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            yield from characteristic.get("commands", {}).items()


def check(frame):
    assert int.from_bytes(frame[:2], "little") == len(frame) - 2
    assert int.from_bytes(frame[-2:], "little") == sum(frame[:-2])


def celsius(raw):
    return int(raw[::-1].hex()) / 10


def test_every_frame_adds_up():
    for vector in SPEC["protocol_details"]["frame"]["test_vectors"].values():
        check(bytes.fromhex(vector))
    for _, command in commands():
        check(bytes(command["value"]))


def test_status_reply_fields():
    reply = bytes.fromhex(SPEC["protocol_details"]["frame"]["test_vectors"]["status_reply"])
    notify = SPEC["services"][0]["characteristics"][1]
    at = {f["name"]: reply[f["offset"] : f["offset"] + f["length"]] for f in notify["format"]}
    assert reply[notify["format_match"]["offset"]] == notify["format_match"]["value"]
    assert celsius(at["max_cool"]) == 30.0
    assert celsius(at["min_cool"]) == 19.0
    assert celsius(at["cool_setpoint"]) == celsius(at["room_temperature"]) == 22.5
    assert at["fan"][0] >> 4 == 4
