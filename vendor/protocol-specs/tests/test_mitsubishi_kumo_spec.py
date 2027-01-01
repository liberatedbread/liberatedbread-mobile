"""Check the kumo request token and the first-generation frame checksums."""

import base64
import hashlib
from pathlib import Path

import yaml

SPEC = Path(__file__).parent.parent / "device-specs/devices/mitsubishi-kumo.yaml"


def _details() -> dict:
    return yaml.safe_load(SPEC.read_text())["protocol_details"]


def test_token_vector():
    token = _details()["token"]
    vector = token["test_vector"]
    serial = bytes.fromhex(vector["crypto_serial"])
    inner = hashlib.sha256(base64.b64decode(vector["password_base64"]) + vector["body"].encode())
    buffer = bytearray(88)
    buffer[0:32] = bytes.fromhex(token["constant"])
    buffer[32:64] = inner.digest()
    buffer[64:66] = b"\x08\x40"
    buffer[79] = serial[8]
    buffer[80:84] = serial[4:8]
    buffer[84:88] = serial[0:4]
    assert hashlib.sha256(buffer).hexdigest() == vector["token"]


def test_gen1_frame_checksums():
    examples = _details()["gen1_frame"]["examples"]
    assert examples
    for name, text in examples.items():
        frame = bytes.fromhex(text)
        assert len(frame) == 22, name
        assert frame[:5].hex() == "fc41013010", name
        assert sum(frame[1:]) % 256 == 0, name
    target = bytes.fromhex(examples["gen1_target_21c"])[5:21]
    assert 31 - target[5] == 21
    assert (target[14] - 128) / 2 == 21
