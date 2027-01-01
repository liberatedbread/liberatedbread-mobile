"""PPPP cameras: LookCam's JSON envelope and the X5's scrambling, against the spec's vectors."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs" / "devices" / "pppp-p2p-camera.yaml").read_text(encoding="utf-8")
)
VECTORS = {v["name"]: v for v in SPEC["protocol_details"]["test_vectors"]}


def test_lookcam_envelope():
    vector = VECTORS["LookCam envelope, LoginDev, time 0, zone 0"]
    text = vector["json"].encode()
    fields = {f["offset"]: f for f in SPEC["protocol_details"]["lookcam"]["envelope"]["fields"]}
    head = bytearray(26)
    head[0:4] = bytes.fromhex(fields[0]["description"])
    head[22:26] = len(text).to_bytes(4, "little")
    assert bytes(head) + text + bytes.fromhex("f4f3f2f1") == bytes.fromhex(vector["bytes"])


def test_x5_scramble():
    vector = VECTORS["X5 scramble"]
    flipped = bytes(b ^ 1 for b in bytes.fromhex(vector["plain"]))
    assert flipped[4:] + flipped[:4] == bytes.fromhex(vector["bytes"])
