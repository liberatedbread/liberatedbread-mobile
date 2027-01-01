"""Check the Rain Bird message envelope and the zone bit order."""

import hashlib
import json
from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

SPEC = Path(__file__).parent.parent / "device-specs/devices/rain-bird.yaml"


def test_encrypted_message_vector():
    vector = yaml.safe_load(SPEC.read_text())["protocol_details"]["encryption"]["test_vector"]
    text = vector["json"].encode()
    key = hashlib.sha256(vector["password"].encode()).digest()
    iv = bytes.fromhex(vector["iv"])
    encryptor = Cipher(algorithms.AES(key), modes.CBC(iv)).encryptor()
    padded = text + bytes(-len(text) % 16)
    sent = hashlib.sha256(text).digest() + iv + encryptor.update(padded) + encryptor.finalize()
    assert sent.hex() == vector["message"]


def test_zone_bits():
    examples = yaml.safe_load(SPEC.read_text())["protocol_details"]["zone_bits"]["examples"]
    for mask, zones in examples.items():
        bits = int.from_bytes(bytes.fromhex(mask), "little")
        assert [n + 1 for n in range(32) if bits >> n & 1] == zones, mask


def test_stated_length_matches_controller_command():
    for name, command in yaml.safe_load(SPEC.read_text())["commands"].items():
        params = json.loads(command.get("example_body", command["body"]))["params"]
        if "data" in params:
            assert len(bytes.fromhex(params["data"])) == params["length"], name
