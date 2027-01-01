"""Parrot Minidrone frames against the layouts the spec declares."""

import struct

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/parrot-minidrones.yaml"))
EXAMPLES = SPEC["protocol_details"]["examples"]


def test_frames_match_the_declared_layout():
    steer = struct.pack("<BBBBHBbbbbI", 2, 1, 2, 0, 2, 1, 0, 50, 0, 0, 0)
    assert steer == bytes.fromhex(EXAMPLES["fly_forward"]["frame"])
    assert struct.pack("<BBBBH", 4, 1, 2, 0, 1) == bytes.fromhex(EXAMPLES["take_off"])


def test_battery_sits_where_the_format_says():
    message = bytes.fromhex(EXAMPLES["battery"]["message"])
    notify = next(c for s in SPEC["services"] for c in s.get("characteristics", [])
                  if c["uuid"].startswith("9a66fb0f"))
    assert message[notify["format_match"]["offset"]] == notify["format_match"]["value"]
    assert message[notify["format"][0]["offset"]] == 80
