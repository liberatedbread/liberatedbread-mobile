"""Recompute the two login examples in the Huawei HiLink spec."""

from __future__ import annotations

import base64
import hashlib
import hmac
from pathlib import Path

import yaml

SPEC = Path(__file__).parents[1] / "device-specs/devices/huawei-hilink-router.yaml"


def load_examples() -> dict:
    return yaml.safe_load(SPEC.read_text())["protocol_details"]["examples"]


def hashed(text: str) -> str:
    return base64.b64encode(hashlib.sha256(text.encode()).hexdigest().encode()).decode()


def sign(key: bytes, message: bytes) -> bytes:
    return hmac.new(key, message, hashlib.sha256).digest()


def test_hash_login() -> None:
    ex = load_examples()
    assert hashed(ex["username"] + hashed(ex["password"]) + ex["token"]) == ex["login_hash"]


def test_challenge_login() -> None:
    ex = load_examples()
    salted = hashlib.pbkdf2_hmac(
        "sha256", ex["password"].encode(), bytes.fromhex(ex["salt"]), ex["iterations"], 32
    )
    auth = ",".join([ex["firstnonce"], ex["servernonce"], ex["servernonce"]]).encode()
    client_key = sign(b"Client Key", salted)
    signature = sign(auth, hashlib.sha256(client_key).digest())
    proof = bytes(a ^ b for a, b in zip(client_key, signature, strict=True))
    assert proof.hex() == ex["clientproof"]
