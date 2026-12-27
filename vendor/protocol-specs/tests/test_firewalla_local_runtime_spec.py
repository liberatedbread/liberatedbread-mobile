# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Offline conformance for the bounded Firewalla local-runtime spec.

This is an independent transcription of the YAML, not an import of the public
Firewalla client. Every key, identifier, ciphertext, and HTTP exchange is
invented. No QR data, owner bundle, private key, network, router mutation,
reset, or revocation is used.
"""

from __future__ import annotations

import base64
import json
from collections.abc import Callable
from pathlib import Path

import pytest
import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = ROOT / "device-specs/devices/firewalla-local-runtime.yaml"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
DEVICE = SPEC["device"]
DETAILS = SPEC["protocol_details"]
RUNTIME = DETAILS["local_runtime"]
CRYPTO = RUNTIME["cryptography"]
VECTORS = CRYPTO["test_vectors"]
KEY_SELECTION = DETAILS["key_selection"]
OWNER_BUNDLE = DETAILS["owner_bundle"]
DURABLE_FIELDS = ["host", "gid", "eid", "aid", "license", "symmetric_key"]


def derive_key(key_material: str) -> bytes:
    """Transcribe cryptography.key_derivation without upstream code."""
    key = key_material[:32].encode("utf-8")
    if len(key) != 32:
        raise ValueError("Firewalla AES key material must produce 32 UTF-8 bytes")
    return key


def pkcs7_pad(plaintext: bytes) -> bytes:
    padding = 16 - len(plaintext) % 16
    return plaintext + bytes([padding]) * padding


def pkcs7_unpad(padded: bytes) -> bytes:
    if not padded or len(padded) % 16:
        raise ValueError("Invalid CBC padded length")
    padding = padded[-1]
    if not 1 <= padding <= 16 or padded[-padding:] != bytes([padding]) * padding:
        raise ValueError("Invalid PKCS7 padding")
    return padded[:-padding]


def encrypt(plaintext: bytes, key_material: str) -> bytes:
    iv = bytes.fromhex(CRYPTO["iv_hex"])
    encryptor = Cipher(algorithms.AES256(derive_key(key_material)), modes.CBC(iv)).encryptor()
    return encryptor.update(pkcs7_pad(plaintext)) + encryptor.finalize()


def decrypt(ciphertext_base64: str, key_material: str) -> bytes:
    ciphertext = base64.b64decode(ciphertext_base64, validate=True)
    iv = bytes.fromhex(CRYPTO["iv_hex"])
    decryptor = Cipher(algorithms.AES256(derive_key(key_material)), modes.CBC(iv)).decryptor()
    padded = decryptor.update(ciphertext) + decryptor.finalize()
    return pkcs7_unpad(padded)


def make_outer(*, include_mtype: bool) -> dict[str, object]:
    outer: dict[str, object] = {
        "message": VECTORS["request_ciphertext_base64"],
        "timestamp": VECTORS["outer_timestamp"],
    }
    if include_mtype:
        outer["mtype"] = "msg"
    return outer


def validate_outer(outer: dict[str, object]) -> None:
    """Accept the two reported outer shapes, not an mtype requirement."""
    assert isinstance(outer["message"], str) and outer["message"]
    assert isinstance(outer["timestamp"], int) and not isinstance(outer["timestamp"], bool)
    assert "mtype" not in outer or outer["mtype"] == "msg"


def select_provisioning_key(vector: dict) -> tuple[str, list[str]]:
    """Transcribe key_selection, including direct-then-rotation unwrap order."""
    calls: list[str] = []

    def unwrap(ciphertext: str) -> str:
        calls.append(ciphertext)
        return vector["unwrap_results"][ciphertext]

    selected = unwrap(vector["direct_ciphertext"])
    rkey_raw = vector["rkey"]
    if isinstance(rkey_raw, str) and rkey_raw:
        try:
            rkey_payload = json.loads(rkey_raw)
            rkey_ciphertext = rkey_payload.get("key")
            if isinstance(rkey_ciphertext, str) and rkey_ciphertext:
                selected = unwrap(rkey_ciphertext)
        except (ValueError, TypeError):
            # The already unwrapped direct plaintext remains selected.
            pass
    return selected, calls


class RuntimeAuthorizationError(Exception):
    pass


class RuntimeNotReadyError(Exception):
    pass


class RuntimeProtocolError(Exception):
    pass


def run_simulated_runtime(
    post: Callable[[], tuple[int, str]],
    decrypt_response: Callable[[str], bytes],
) -> dict:
    """Transcribe the bounded response and HTTP status contract."""
    status, response_text = post()
    if status == 401:
        status, response_text = post()
        if status == 401:
            raise RuntimeAuthorizationError
    if status == 412:
        raise RuntimeNotReadyError
    if status != 200:
        raise RuntimeProtocolError

    response = json.loads(response_text)
    if not isinstance(response, dict):
        raise RuntimeProtocolError
    if response.get("error"):
        raise RuntimeProtocolError
    message = response.get("message")
    if not isinstance(message, str) or not message:
        raise RuntimeProtocolError

    decrypted = json.loads(decrypt_response(message))
    if not isinstance(decrypted, dict) or decrypted.get("code") != 200:
        raise RuntimeProtocolError
    data = decrypted.get("data")
    if not isinstance(data, dict):
        raise RuntimeProtocolError
    return data


def redact(value: object) -> object:
    """Recursive case-insensitive redaction declared by owner_bundle."""
    if isinstance(value, dict):
        redacted = {}
        for key, item in value.items():
            if key.lower() in OWNER_BUNDLE["redaction"]["keys"]:
                redacted[key] = OWNER_BUNDLE["redaction"]["replacement"]
            else:
                redacted[key] = redact(item)
        return redacted
    if isinstance(value, list):
        return [redact(item) for item in value]
    return value


def test_scope_is_read_only_identify_only_and_exactly_four_models():
    assert DEVICE["integration"] == "identify_only"
    assert DEVICE["testing"]["status"] == "untested"
    assert {variant["model"] for variant in DEVICE["variants"]} == {
        "Gold",
        "Gold Plus",
        "Gold SE",
        "Purple",
    }
    assert all(variant["verification"] == "reported" for variant in DEVICE["variants"])
    assert RUNTIME["read_only"] is True
    assert RUNTIME["verification"] == "reported"
    assert not {"commands", "entities", "services", "bluetooth_classic"} & SPEC.keys()
    assert len(SPEC["http_endpoints"]) == 1
    assert SPEC["http_endpoints"][0]["path"] == "/v1/encipher/message/{gid}"
    setup_types = {method["type"] for method in DEVICE["setup"]["methods"]}
    assert setup_types == {"cloud_account"}
    assert "procedures" not in DEVICE["setup"]["factory_reset"]


def test_offline_and_reset_evidence_is_not_promoted_to_hardware_verification():
    offline = DETAILS["offline_continuity"]
    assert offline["status"] == "likely"
    assert offline["verification"] == "hypothesis"
    assert offline["hardware_verified"] is False
    assert offline["static_evidence"]["verification"] == "reported"
    assert offline["static_evidence"]["models"] == ["Gold", "Purple"]
    assert offline["model_boundaries"]["Gold Plus"] == "unestablished_no_offline_inference"
    assert offline["model_boundaries"]["Gold SE"] == "unestablished_no_offline_inference"
    assert offline["reset_boundary"]["verification"] == "reported"
    assert offline["reset_boundary"]["hardware_verified"] is False
    assert offline["reset_boundary"]["owner_bundle_can_restore_box_state"] is False


def test_crypto_contract_matches_the_independent_transcription():
    assert CRYPTO["algorithm"] == "AES-256-CBC"
    assert VECTORS["key_material"] == "firewalla-spec-vector-key-0001!!"
    assert len(VECTORS["key_material"]) == 32
    assert derive_key(VECTORS["key_material"]) == bytes.fromhex(VECTORS["key_hex"])
    assert len(derive_key(VECTORS["key_material"])) == 32
    assert VECTORS["iv_hex"] == "00" * 16
    assert "PKCS7" in CRYPTO["padding"]
    assert "full 0x10 block" in CRYPTO["padding"]
    with pytest.raises(ValueError):
        derive_key("short")


@pytest.mark.parametrize("exchange", ["request", "response"])
def test_aes_known_answers_encrypt_and_round_trip(exchange: str):
    plaintext = VECTORS[f"{exchange}_plaintext"].encode("utf-8")
    expected_base64 = VECTORS[f"{exchange}_ciphertext_base64"]
    expected_ciphertext = base64.b64decode(expected_base64)

    actual_ciphertext = encrypt(plaintext, VECTORS["key_material"])
    assert actual_ciphertext == expected_ciphertext
    assert base64.b64encode(actual_ciphertext).decode("ascii") == expected_base64
    assert decrypt(expected_base64, VECTORS["key_material"]) == plaintext


def test_pkcs7_full_block_and_round_trip():
    plaintext = bytes(range(32))
    assert len(plaintext) == 32
    ciphertext = encrypt(plaintext, VECTORS["key_material"])
    assert len(ciphertext) == 48
    assert decrypt(base64.b64encode(ciphertext).decode(), VECTORS["key_material"]) == plaintext


def test_request_vector_is_the_bounded_compact_init_envelope():
    plaintext = VECTORS["request_plaintext"]
    request = json.loads(plaintext)
    assert plaintext == json.dumps(request, separators=(",", ":"))
    assert request["mtype"] == "msg"
    message = request["message"]
    assert message["obj"]["mtype"] == "init"
    assert message["obj"]["id"] == VECTORS["synthetic_message_id"]
    assert message["obj"]["data"] == {
        "get": "0.0.0.0",
        "includeInactiveHosts": True,
    }
    assert message["appInfo"]["eid"] == VECTORS["synthetic_eid"]
    assert "aid" not in plaintext
    assert "license" not in plaintext


def test_response_vector_decodes_to_an_init_data_object():
    response = {"message": VECTORS["response_ciphertext_base64"]}
    decrypted = json.loads(decrypt(response["message"], VECTORS["key_material"]))
    assert decrypted == {"code": 200, "data": {}}


@pytest.mark.parametrize("include_mtype", [False, True])
def test_outer_mtype_is_optional(include_mtype: bool):
    outer = make_outer(include_mtype=include_mtype)
    validate_outer(outer)
    compact = json.dumps(outer, separators=(",", ":"))
    assert ("\"mtype\":\"msg\"" in compact) is include_mtype
    validate_outer(json.loads(compact))
    inner = json.loads(decrypt(outer["message"], VECTORS["key_material"]))
    assert inner["mtype"] == "msg"
    assert inner["message"]["mtype"] == "msg"


def test_endpoint_uses_documentation_host_and_synthetic_gid():
    transport = RUNTIME["transport"]
    gid = "10000000-0000-4000-8000-000000000001"
    path = transport["path_template"].format(gid=gid)
    url = f"{transport['scheme']}://192.0.2.44:{transport['port']}{path}"
    assert url == (
        "http://192.0.2.44:8833/v1/encipher/message/"
        "10000000-0000-4000-8000-000000000001"
    )


@pytest.mark.parametrize(
    "vector_name",
    ["direct", "rotation", "malformed_rotation", "missing_rotation_key"],
)
def test_direct_rotation_and_malformed_metadata_match_retained_tests(vector_name: str):
    vector = KEY_SELECTION["test_vectors"][vector_name]
    selected, calls = select_provisioning_key(vector)
    assert selected == vector["expected_key"]
    assert calls == vector["expected_unwrap_calls"]


def test_rotation_vector_unwraps_direct_before_rotation():
    vector = KEY_SELECTION["test_vectors"]["rotation"]
    selected, calls = select_provisioning_key(vector)
    assert selected == "synthetic-rotation-key"
    assert calls == ["synthetic-direct-ciphertext", "synthetic-rotation-ciphertext"]


def test_http_412_is_one_attempt_not_ready_without_decrypt_or_key_fallback():
    posts = 0
    decrypt_calls = 0

    def post() -> tuple[int, str]:
        nonlocal posts
        posts += 1
        return 412, '{"error":{}}'

    def decrypt_response(message: str) -> bytes:
        nonlocal decrypt_calls
        decrypt_calls += 1
        return decrypt(message, VECTORS["key_material"])

    with pytest.raises(RuntimeNotReadyError):
        run_simulated_runtime(post, decrypt_response)
    assert posts == 1
    assert decrypt_calls == 0
    behavior = RUNTIME["response_contract"]["http_statuses"][412]
    assert behavior["classification"] == "temporary_local_runtime_not_ready"
    assert behavior["maximum_additional_posts_after_412"] == 0
    assert behavior["direct_key_fallback"] is False


def test_http_401_retries_once_then_stops():
    posts = 0

    def post() -> tuple[int, str]:
        nonlocal posts
        posts += 1
        return 401, "{}"

    def decrypt_response(_message: str) -> bytes:
        raise AssertionError("401 responses must not be decrypted")

    with pytest.raises(RuntimeAuthorizationError):
        run_simulated_runtime(post, decrypt_response)
    assert posts == 2


def test_http_401_then_412_stops_after_two_posts_without_decryption():
    responses = iter([(401, "{}"), (412, '{"error":{}}')])
    posts = 0
    decrypt_calls = 0

    def post() -> tuple[int, str]:
        nonlocal posts
        posts += 1
        if posts > 2:
            raise AssertionError("412 must not trigger a third POST")
        return next(responses)

    def decrypt_response(message: str) -> bytes:
        nonlocal decrypt_calls
        decrypt_calls += 1
        return decrypt(message, VECTORS["key_material"])

    with pytest.raises(RuntimeNotReadyError):
        run_simulated_runtime(post, decrypt_response)
    assert posts == 2
    assert decrypt_calls == 0


def test_simulated_success_uses_the_response_known_answer():
    posts = 0

    def post() -> tuple[int, str]:
        nonlocal posts
        posts += 1
        body = json.dumps({"message": VECTORS["response_ciphertext_base64"]})
        return 200, body

    data = run_simulated_runtime(
        post,
        lambda message: decrypt(message, VECTORS["key_material"]),
    )
    assert data == {}
    assert posts == 1


def test_durable_bundle_is_exactly_six_fields_and_excludes_private_key():
    assert OWNER_BUNDLE["durable_fields"] == DURABLE_FIELDS
    assert OWNER_BUNDLE["redaction"]["keys"] == DURABLE_FIELDS
    assert set(OWNER_BUNDLE["field_roles"]) == set(DURABLE_FIELDS)
    license_role = OWNER_BUNDLE["field_roles"]["license"]
    assert "Raw QR/box-license UUID retained unchanged" in license_role
    assert "stable box identity and reauthentication" in license_role
    assert "explicitly not the full cloud-issued license object" in license_role
    assert set(OWNER_BUNDLE["excluded_fields"]) == {
        "provisioning_rsa_private_key",
        "qr_rendezvous_data",
    }
    assert set(OWNER_BUNDLE["public_fixture"]) == set(DURABLE_FIELDS)
    assert set(OWNER_BUNDLE["public_fixture"].values()) == {"**REDACTED**"}
    assert {"diagnostics", "fixtures"} <= set(OWNER_BUNDLE["redaction"]["apply_to"])


def test_all_six_fields_are_redacted_from_diagnostics_and_fixtures():
    raw_bundle = {
        "host": "192.0.2.44",
        "gid": "10000000-0000-4000-8000-000000000001",
        "eid": VECTORS["synthetic_eid"],
        "aid": "10000000-0000-4000-8000-000000000003",
        "license": "synthetic-license-not-valid",
        "symmetric_key": VECTORS["key_material"],
    }
    raw = {
        "entry_data": raw_bundle,
        "nested": [{"GID": raw_bundle["gid"], "safe": "retained"}],
        "safe": "retained",
    }
    for _output_kind in ("diagnostics", "fixtures"):
        sanitized = redact(raw)
        assert sanitized["entry_data"] == OWNER_BUNDLE["public_fixture"]
        assert sanitized["nested"] == [
            {"GID": "**REDACTED**", "safe": "retained"}
        ]
        assert sanitized["safe"] == "retained"
        serialized = json.dumps(sanitized)
        for secret in raw_bundle.values():
            assert secret not in serialized


def test_verified_model_specific_manual_links_are_declared():
    manuals = [entry for entry in SPEC["helpful_urls"] if entry.get("kind") == "manual"]
    assert {entry["title"] for entry in manuals} == {
        "Firewalla Gold installation tutorial",
        "Firewalla Gold Plus installation tutorial",
        "Firewalla Gold SE installation tutorial",
        "Firewalla Purple installation tutorial",
    }
    for entry in manuals:
        model = entry["title"].removeprefix("Firewalla ").removesuffix(
            " installation tutorial"
        )
        assert model in entry["description"]
        assert entry["url"].startswith("https://help.firewalla.com/")
