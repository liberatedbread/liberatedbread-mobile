"""The Wallbox request frame: EaE, length, JSON and an additive checksum."""

import json
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/wallbox-pulsar.yaml").read_text()
)


def test_frame_vector():
    vector = SPEC["protocol_details"]["frame"]["test_vector"]
    body = vector["json"].encode()
    frame = b"EaE" + bytes([len(body)]) + body
    frame += bytes([sum(frame) & 0xFF])
    assert frame == bytes.fromhex(vector["frame"])


def test_requests_are_compact_json():
    for name, command in SPEC["commands"].items():
        example = command.get("example_body")
        if example is None:
            continue
        request = json.loads(example)
        assert list(request) == ["met", "par", "id"], name
        assert json.dumps(request, separators=(",", ":")) == example
        assert f'"met":"{request["met"]}"' in command["body"]
