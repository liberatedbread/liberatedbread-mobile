# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the Fujitsu FGLair (Ayla LAN mode) spec's crypto is what it says.

`device-specs/devices/fujitsu-fglair.yaml` publishes, under
`protocol_details.ayla_lan`, the rules a LAN client follows once it holds a
unit's cloud-issued LAN key: the HMAC-SHA256 key derivation from the two
randoms and two times of the key exchange, AES-256-CBC with zero padding and
a CBC chain that continues across messages in one direction, and an
HMAC-SHA256 signature over the unpadded plaintext. It also publishes test
vectors built from invented inputs.

This module transcribes those rules using the standard library (HMAC,
Base64, JSON) plus `cryptography` for the AES block cipher, imports none of
the repository's code, and holds the transcription to the spec's own vectors
-- the contract `tests/test_wemo_spec.py` keeps for the Wemo crypto. It then
checks that the documented command templates render to the plaintexts the
vectors encrypt, and that the property code tables agree everywhere the spec
states them.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import re
from pathlib import Path

import pytest
import yaml

algorithms = pytest.importorskip("cryptography.hazmat.primitives.ciphers.algorithms")
from cryptography.hazmat.primitives.ciphers import Cipher, modes  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "fujitsu-fglair.yaml"
PLACEHOLDER = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def vectors(spec) -> dict:
    return spec["protocol_details"]["ayla_lan"]["test_vectors"]


def _hmac(key: bytes, msg: bytes) -> bytes:
    return hmac.new(key, msg, hashlib.sha256).digest()


def _build_key(lan_key: bytes, msg: bytes) -> bytes:
    # build_key(m) = HMAC(lan_key, HMAC(lan_key, m) || m)
    return _hmac(lan_key, _hmac(lan_key, msg) + msg)


def _key_set(lan_key: bytes, seed: bytes) -> dict:
    return {
        "sign_key": _build_key(lan_key, seed + b"0"),
        "crypto_key": _build_key(lan_key, seed + b"1"),
        "iv": _build_key(lan_key, seed + b"2")[:16],
    }


def _derive(v: dict) -> dict:
    lan_key = v["lanip_key"].encode("utf-8")
    r1, r2 = v["random_1"].encode(), v["random_2"].encode()
    t1, t2 = str(v["time_1"]).encode(), str(v["time_2"]).encode()
    return {
        "client_to_module": _key_set(lan_key, r1 + r2 + t1 + t2),
        "module_to_client": _key_set(lan_key, r2 + r1 + t2 + t1),
    }


def _zero_pad(data: bytes) -> bytes:
    return data + b"\x00" * (-len(data) % 16)


def test_derived_keys_match_the_published_vectors(vectors):
    derived = _derive(vectors)
    for direction in ("client_to_module", "module_to_client"):
        for name in ("sign_key", "crypto_key", "iv"):
            assert derived[direction][name].hex() == vectors[direction][name], (direction, name)
    assert len(derived["client_to_module"]["crypto_key"]) == 32  # AES-256


def test_messages_encrypt_and_sign_with_a_chained_cbc(vectors):
    keys = _derive(vectors)
    encryptors = {
        d: Cipher(algorithms.AES(k["crypto_key"]), modes.CBC(k["iv"])).encryptor()
        for d, k in keys.items()
    }
    for msg in vectors["messages"]:
        direction = msg["direction"]
        plaintext = msg["plaintext"].encode("utf-8")
        enc = base64.b64encode(encryptors[direction].update(_zero_pad(plaintext))).decode()
        sign = base64.b64encode(_hmac(keys[direction]["sign_key"], plaintext)).decode()
        assert enc == msg["enc"], msg["plaintext"]
        assert sign == msg["sign"], msg["plaintext"]


def test_second_message_really_depends_on_the_chain(vectors):
    """Resetting the IV per message (the obvious mistake) must not reproduce message 2."""
    keys = _derive(vectors)["client_to_module"]
    second = [m for m in vectors["messages"] if m["direction"] == "client_to_module"][1]
    fresh = Cipher(algorithms.AES(keys["crypto_key"]), modes.CBC(keys["iv"])).encryptor()
    wrong = base64.b64encode(fresh.update(_zero_pad(second["plaintext"].encode()))).decode()
    assert wrong != second["enc"]


def test_module_datapoint_decrypts_verifies_and_parses(vectors, spec):
    keys = _derive(vectors)["module_to_client"]
    msg = next(m for m in vectors["messages"] if m["direction"] == "module_to_client")
    dec = Cipher(algorithms.AES(keys["crypto_key"]), modes.CBC(keys["iv"])).decryptor()
    plaintext = dec.update(base64.b64decode(msg["enc"])).rstrip(b"\x00")
    assert base64.b64encode(_hmac(keys["sign_key"], plaintext)).decode() == msg["sign"]
    body = json.loads(plaintext)
    assert body == json.loads(spec["payload_formats"]["FglairDatapoint"]["example"])
    fields = {f["name"]: f for f in spec["payload_formats"]["FglairDatapoint"]["fields"]}
    target = fields[body["data"]["name"]]
    assert body["data"]["value"] * target["scale"] == pytest.approx(24.0)


def _render(command: dict) -> str:
    """Fill a body template from the values its example_body uses, by matching."""
    body = command["body"]
    pattern = re.escape(body)
    for name in PLACEHOLDER.findall(body):
        pattern = pattern.replace(re.escape("{" + name + "}"), f"(?P<{name}>[^,\"}}]+)", 1)
    m = re.fullmatch(pattern, command["example_body"])
    assert m, f"example_body does not fit the template: {command['example_body']}"
    rendered = body
    for name, value in m.groupdict().items():
        rendered = rendered.replace("{" + name + "}", value, 1)
    return rendered


def test_every_command_template_declares_its_placeholders_and_fits_its_example(spec):
    for key, command in spec["commands"].items():
        declared = set(command.get("parameters", {}))
        used = set(PLACEHOLDER.findall(command["body"]))
        assert used == declared, key
        rendered = _render(command)
        assert json.loads(rendered) == json.loads(command["example_body"]), key


def test_vector_plaintexts_are_the_command_examples(spec, vectors):
    outgoing = [m["plaintext"] for m in vectors["messages"] if m["direction"] == "client_to_module"]
    examples = {spec["commands"][k]["example_body"] for k in ("set_operation_mode", "set_temperature")}
    assert set(outgoing) == examples


def test_operation_mode_and_fan_codes_agree_across_the_spec(spec):
    props = spec["protocol_details"]["ayla_lan"]["fujitsu_properties"]
    fields = {f["name"]: f for f in spec["payload_formats"]["FglairDatapoint"]["fields"]}
    modes_text = "0 off, 1 on, 2 auto, 3 cool, 4 dry, 5 fan, 6 heat"
    fan_text = "0 quiet, 1 low, 2 medium, 3 high, 4 auto"
    assert modes_text in props["operation_mode"]
    assert modes_text in fields["operation_mode"]["description"]
    assert modes_text in spec["commands"]["set_operation_mode"]["parameters"]["mode"]["description"]
    assert fan_text in props["fan_speed"]
    assert fan_text in fields["fan_speed"]["description"]
    assert fan_text in spec["commands"]["set_fan_speed"]["parameters"]["fan"]["description"]


def test_sensed_temperature_mapping_matches_its_published_range(spec):
    field = next(
        f for f in spec["payload_formats"]["FglairDatapoint"]["fields"]
        if f["name"] == "display_temperature"
    )

    def to_c(raw: int) -> float:
        return raw * field["scale"] + field["value_offset"]

    assert to_c(4000) == pytest.approx(-10.0)
    assert to_c(9500) == pytest.approx(45.0)


def test_local_reg_example_uses_a_placeholder_address(spec):
    body = json.loads(spec["commands"]["register_local"]["example_body"])["local_reg"]
    last = int(body["ip"].rsplit(".", 1)[1])
    assert body["ip"].startswith("192.168.1.") and 50 <= last <= 59
    assert body["uri"] == "/local_lan"


def test_no_real_looking_secret_is_published(spec):
    v = spec["protocol_details"]["ayla_lan"]["test_vectors"]
    assert "NotReal" in v["lanip_key"]
    assert "Example" in v["random_1"] and "Example" in v["random_2"]
