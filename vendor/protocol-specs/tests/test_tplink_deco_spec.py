"""Rebuild the Deco envelope's data and signing text from the spec's recipe."""

import base64
import hashlib
from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load((ROOT / "device-specs/devices/tplink-deco.yaml").read_text())
VECTOR = SPEC["protocol_details"]["web_session"]["envelope"]["test_vector"]


def build(vector):
    plain = vector["request"].encode()
    pad = 16 - len(plain) % 16
    key, iv = vector["aes_key"].encode(), vector["aes_iv"].encode()
    aes = Cipher(algorithms.AES(key), modes.CBC(iv)).encryptor()
    data = base64.b64encode(aes.update(plain + bytes([pad]) * pad) + aes.finalize()).decode()
    digest = hashlib.md5((vector["username"] + vector["password"]).encode()).hexdigest()
    total = vector["seq"] + len(data)
    return data, f"k={vector['aes_key']}&i={vector['aes_iv']}&h={digest}&s={total}"


def test_envelope_matches_the_published_vector():
    assert build(VECTOR) == (VECTOR["data"], VECTOR["sign_text"])
