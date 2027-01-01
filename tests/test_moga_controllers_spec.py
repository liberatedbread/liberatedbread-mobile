"""MOGA serial frames: the XOR byte and the 12-byte state layout."""

from functools import reduce
from operator import xor

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/moga-controllers.yaml"))
EXAMPLES = SPEC["protocol_details"]["examples"]


def test_examples_carry_a_valid_xor():
    frames = [EXAMPLES["set_controller_1"], EXAMPLES["poll_state_1"],
              EXAMPLES["state_a_pressed"]["frame"]]
    for text in frames:
        frame = bytes.fromhex(text)
        assert frame[1] == len(frame)
        assert reduce(xor, frame[:-1]) == frame[-1]


def test_state_example_decodes_as_described():
    frame = bytes.fromhex(EXAMPLES["state_a_pressed"]["frame"])
    out = {}
    for field in SPEC["commands"]["poll_state"]["response"]["format"]:
        raw = frame[field["offset"]]
        if field["type"] == "int8":
            raw = int.from_bytes([raw], "big", signed=True)
        mask = field.get("mask")
        out[field["name"]] = (raw & mask) // (mask & -mask) if mask else raw
    assert {k for k, v in out.items() if v} == {
        "report", "controller_id", "a", "left_y", "version"}
    assert (out["left_y"], out["version"]) == (127, 2)
