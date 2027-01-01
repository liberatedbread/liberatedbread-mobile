"""Pit Boss frames and password coding, checked against the spec's samples."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/pit-boss-grills.yaml").read_text()
)
DETAILS = SPEC["protocol_details"]


def offsets(table, board):
    return next(v for k, v in DETAILS[table].items() if board in k.split(", "))


def digits(data, at):
    return data[at] * 100 + data[at + 1] * 10 + data[at + 2]


def test_sample_frames():
    temps = bytes.fromhex(DETAILS["sample_frames"]["temperatures"])
    at = offsets("temperature_offsets", "PBL")
    assert digits(temps, at["probe_1"]) == 161
    assert digits(temps, at["grill_target"]) == 225
    assert digits(temps, at["grill"]) == 215
    assert temps[at["fahrenheit"]] == 1
    status = bytes.fromhex(DETAILS["sample_frames"]["status"])
    at = offsets("status_offsets", "PBL")
    assert status[at["module_on"]] == 1 and status[at["no_pellets"]] == 0
    assert status[at["fahrenheit"]] == 1 and status[at["recipe_step"]] == 1
    clock = at["recipe_hours_minutes_seconds"]
    assert list(status[clock : clock + 3]) == [4, 12, 59]


def timed_key(key, uptime):
    left, out, n = list(key), [], max(uptime - 5, 0) // 10
    while len(left) > 1:
        v = left.pop(n % len(left))
        out.append((v ^ n) & 255)
        n = (n * v + v) & 255
    return out + left


def test_password_coding():
    for sample in DETAILS["password"]["samples"]:
        key = list(DETAILS["password"]["key"])
        if sample.get("uptime") is not None:
            key = timed_key(key, sample["uptime"])
        out = bytearray()
        for i, byte in enumerate(bytes(16) + b"\xff" + sample["text"].encode()):
            out.append(byte ^ key[i % 8])
            j = (i + 1) % 8
            key[j] = ((key[j] ^ out[-1]) + i) & 255
        assert out.hex() == sample["coded"]
