"""Check the HNAP login vector of the D-Link mydlink Home spec."""

import hashlib
import hmac
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/dlink-mydlink-home.yaml"


def _hmac_md5(key: str, text: str) -> str:
    return hmac.new(key.encode(), text.encode(), hashlib.md5).hexdigest().upper()


def test_login_vector() -> None:
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    vector = spec["protocol_details"]["test_vector"]
    private_key = _hmac_md5(vector["public_key"] + vector["pin"], vector["challenge"])
    assert private_key == vector["private_key"]
    assert _hmac_md5(private_key, vector["challenge"]) == vector["login_password"]
    action = '"http://purenetworks.com/HNAP1/GetDeviceSettings"'
    header = f"{_hmac_md5(private_key, vector['time'] + action)} {vector['time']}"
    assert header == vector["hnap_auth_get_device_settings"]
