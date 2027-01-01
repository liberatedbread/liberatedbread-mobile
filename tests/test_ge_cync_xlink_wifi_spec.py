"""Check the Cync stand-in server frames: lengths and sums."""

import pathlib

import yaml

DETAILS = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/ge-cync-xlink-wifi.yaml").read_text()
)["protocol_details"]


def test_command_vectors_follow_the_stated_frame():
    commands = DETAILS["commands"]
    vectors = [bytes.fromhex(v["bytes"]) for v in commands["test_vectors"] if "bytes" in v]
    for frame, name in zip(vectors, ("power", "colour"), strict=True):
        assert frame[0] == 0x73
        assert int.from_bytes(frame[3:5], "big") == len(frame) - 5
        data = frame[12:]
        op = int(commands[name]["op"], 16)
        assert (data[0], data[-1]) == (0x7E, 0x7E)
        assert (data[6], data[16]) == (op, op)
        assert data[7] == int(commands[name]["kind"], 16)
        assert data[1] == data[9]
        assert sum(data[6:-2]) & 0xFF == data[-2]


def test_state_request_sum():
    text = DETAILS["state_request"]["data"].split(" with ")[1]
    data = bytes.fromhex(text)
    assert sum(data[6:-2]) & 0xFF == data[-2]
