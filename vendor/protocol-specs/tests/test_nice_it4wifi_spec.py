"""Check the request signature of the Nice IT4WIFI from synthetic values."""

import base64
import hashlib
import pathlib

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/nice-it4wifi.yaml").read_text()
)


def sign(text, session):
    return base64.b64encode(hashlib.sha256(hashlib.sha256(text).digest() + session).digest())


def test_signature_recipe():
    assert SPEC["protocol_details"]["message"]["signature"].endswith(
        "base64(SHA-256(SHA-256(text before Sign) + session key))."
    )
    session = bytes.fromhex("00112233445566778899aabbccddeeff" * 2)
    text = (
        b'<Request gw="" id="513" protocolType="NHK" protocolVersion="1.0" '
        b'source="ios_app_XXXXXXX" target="AA:BB:CC:DD:EE:FF" type="STATUS">\r\n   '
    )
    assert sign(text, session) == b"4UjQJW0e0KinBZZ1I+t9tcY06717Uy9L1RBZuhorOmA="
