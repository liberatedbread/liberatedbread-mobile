"""Run the vendor's published login examples through the spec's recipe."""

import hashlib
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load((ROOT / "device-specs/devices/avm-fritzbox.yaml").read_text())
LOGIN = SPEC["protocol_details"]["login"]


def test_pbkdf2_response():
    vector = LOGIN["pbkdf2"]["test_vector"]
    _, iter1, salt1, iter2, salt2 = vector["challenge"].split("$")
    first = hashlib.pbkdf2_hmac("sha256", vector["password"].encode(), bytes.fromhex(salt1), int(iter1))
    second = hashlib.pbkdf2_hmac("sha256", first, bytes.fromhex(salt2), int(iter2))
    assert f"{salt2}${second.hex()}" == vector["response"]


def test_md5_response():
    vector = LOGIN["md5"]["test_vector"]
    text = f"{vector['challenge']}-{vector['password']}"
    text = "".join(char if ord(char) < 256 else "." for char in text)
    digest = hashlib.md5(text.encode("utf-16-le")).hexdigest()
    assert f"{vector['challenge']}-{digest}" == vector["response"]
