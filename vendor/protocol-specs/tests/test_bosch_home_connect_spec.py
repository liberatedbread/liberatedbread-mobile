"""Home Connect port-80 protection: key derivation and the chained tag."""

import hashlib
import hmac
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/bosch-home-connect.yaml").read_text()
)
SAMPLE = SPEC["protocol_details"]["port_80"]["sample"]


def mac(key, data):
    return hmac.new(key, data, hashlib.sha256).digest()


def test_keys_and_chained_tags():
    raw = {k[:-4]: bytes.fromhex(v) for k, v in SAMPLE.items() if k.endswith("_hex")}
    assert mac(raw["psk"], b"ENC") == raw["encryption_key"]
    assert mac(raw["psk"], b"MAC") == raw["tag_key"]

    def tag(direction, last):
        return mac(raw["tag_key"], raw["iv"] + direction + last + raw["encrypted"])[:16]

    first = tag(b"\x45", bytes(16))
    assert first == raw["first_sent_tag"]
    assert tag(b"\x45", first) == raw["second_sent_tag"]
    assert tag(b"\x43", bytes(16)) == raw["first_received_tag"]
