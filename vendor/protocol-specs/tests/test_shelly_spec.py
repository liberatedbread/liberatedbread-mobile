"""Check the Shelly spec's digest and Bluetooth framing examples."""

import hashlib
import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/shelly.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def _sha(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


def test_gen2_digest_vector() -> None:
    """Both forms of the digest give the values the spec prints."""
    vec = DETAILS["gen2_digest"]["test_vector"]
    ha1 = _sha(f"admin:{vec['realm']}:{vec['password']}")
    assert ha1 == vec["ha1"]

    def response(ha2: str) -> str:
        return _sha(f"{ha1}:{vec['nonce']}:{vec['nc']}:{vec['cnonce']}:auth:{ha2}")

    assert response(_sha("dummy_method:dummy_uri")) == vec["rpc_response"]
    assert response(_sha(vec["http_request"])) == vec["http_response"]


def test_ble_length_prefix() -> None:
    """The request length is a big-endian uint32 count of bytes."""
    ble = DETAILS["ble_rpc"]
    size = len(ble["example_request"].encode())
    assert struct.pack(">I", size).hex() == ble["example_length_hex"]
