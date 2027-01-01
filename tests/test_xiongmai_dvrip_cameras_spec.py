"""The Xiongmai password hash matches the vectors in the spec."""

import hashlib
import string
from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parents[1] / "device-specs/devices/xiongmai-dvrip-cameras.yaml"
DETAILS = yaml.safe_load(SPEC.read_text())["protocol_details"]


ALPHABET = string.digits + string.ascii_uppercase + string.ascii_lowercase


def test_password_hash_vectors():
    for password, expected in DETAILS["password_hash"]["vectors"].items():
        digest = hashlib.md5(password.encode()).digest()
        pairs = zip(digest[::2], digest[1::2], strict=True)
        assert "".join(ALPHABET[sum(pair) % 62] for pair in pairs) == expected
