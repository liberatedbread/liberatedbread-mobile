"""Check the Plejd login answer against the stated vector."""

import hashlib
import pathlib

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/plejd-mesh.yaml").read_text()
)


def test_login_answer():
    vector = SPEC["protocol_details"]["test_vector"]
    key = bytes.fromhex(vector["site_key"])
    challenge = bytes.fromhex(vector["challenge"])
    digest = hashlib.sha256(bytes(a ^ b for a, b in zip(key, challenge, strict=True))).digest()
    answer = bytes(a ^ b for a, b in zip(digest[:16], digest[16:], strict=True))
    assert answer.hex() == vector["login_answer"]
