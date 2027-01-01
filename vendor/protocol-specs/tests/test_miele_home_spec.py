"""The Miele request signature."""

import hashlib
import hmac
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/miele-home.yaml").read_text(encoding="utf-8")
)


def test_signature_vector():
    v = SPEC["protocol_details"]["signature"]["test_vector"]
    lines = [v["method"], f"{v['host']}/{v['path']}", v["content_type"], v["accept"], v["date"]]
    text = "\n".join(lines) + "\n"
    digest = hmac.new(bytes.fromhex(v["key_hex"]), text.encode(), hashlib.sha256)
    assert digest.hexdigest().upper() == v["signature"]
