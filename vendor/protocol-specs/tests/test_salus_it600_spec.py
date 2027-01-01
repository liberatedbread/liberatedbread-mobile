"""Check the Salus gateway key against the spec's worked example."""

import hashlib
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/salus-it600.yaml").read_text()
)


def test_key_from_euid():
    vector = SPEC["protocol_details"]["encryption"]["test_vector"]
    digest = hashlib.md5(f"Salus-{vector['euid'].lower()}".encode()).digest()
    assert (digest + bytes(16)).hex() == vector["aes_256_key"]
    padded = len(vector["plaintext"]) // 16 * 16 + 16
    assert len(bytes.fromhex(vector["ciphertext"])) == padded
