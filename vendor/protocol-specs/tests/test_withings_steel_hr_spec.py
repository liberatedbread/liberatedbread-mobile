"""Withings Steel HR: the login proof and message nesting."""

import hashlib
import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "withings-steel-hr.yaml"
    ).read_text(encoding="utf-8")
)


DETAILS = SPEC["protocol_details"]


def split(data):
    """Cut a run of structures into (type, payload) pairs."""
    out = []
    while data:
        kind, length = struct.unpack_from(">HH", data)
        out.append((kind, data[4 : 4 + length]))
        assert len(out[-1][1]) == length
        data = data[4 + length :]
    return out


def test_login_proof():
    auth = DETAILS["authentication"]
    vector = auth["test_vector"]
    secret = auth["secret"].encode()
    proof = hashlib.sha1(bytes.fromhex(vector["challenge"]) + vector["address"].encode() + secret)
    assert proof.hexdigest() == vector["proof"]


def test_battery_and_time_vectors():
    message = bytes.fromhex(DETAILS["test_vectors"]["battery_message"]["message"])
    assert message[0] == 1
    [(kind, inner)] = split(message[1:])
    [(structure, battery)] = split(inner)
    assert kind == structure == 1284
    assert battery[0] == 71 and battery[1] == 2
    assert struct.unpack_from(">I", battery, 2)[0] == 3841
    [(kind, clock)] = split(bytes.fromhex(DETAILS["test_vectors"]["time"]["structure"]))
    assert kind == 1281
    assert struct.unpack(">IiIi", clock) == (954583200, 7200, 972518400, 2400)


def test_command_lengths_nest():
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    sizes = {"uint8": 1, "int16": 2, "uint32": 4, "int32": 4}
    for name, command in commands.items():
        raw = b""
        for part in command.get("value") or command["template"]:
            if isinstance(part, int):
                raw += bytes([part])
            else:
                raw += bytes(sizes[command["parameters"][part.strip("{}")]["type"]])
        [(kind, inner)] = split(raw[1:])
        assert raw[0] == 1 and kind in DETAILS["messages"], name
        split(inner)
