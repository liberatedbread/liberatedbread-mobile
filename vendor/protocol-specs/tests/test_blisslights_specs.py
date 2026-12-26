"""Independent vectors for the bounded BlissLights legacy and Evolve specs.

AES, Telink session/framing, response parsing and Evolve DP codecs are
transcribed here using only the standard library. No research client or
repository implementation is imported. PyYAML only loads the specifications;
pytest only provides parametrization and exception assertions.
"""

from __future__ import annotations

import base64
import hmac
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parent.parent
LEGACY = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "blisslights-sky-lite-2.yaml").read_text(
        encoding="utf-8"
    )
)
EVOLVE = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "blisslights-sky-lite-evolve.yaml").read_text(
        encoding="utf-8"
    )
)
TUYA_GENERIC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "tuya-generic-device.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = LEGACY["protocol_details"]
VECTORS = DETAILS["test_vectors"]


def _hex(value: str) -> bytes:
    return bytes.fromhex(value)


_SBOX = _hex(
    "637c777bf26b6fc53001672bfed7ab76"
    "ca82c97dfa5947f0add4a2af9ca472c0"
    "b7fd9326363ff7cc34a5e5f171d83115"
    "04c723c31896059a071280e2eb27b275"
    "09832c1a1b6e5aa0523bd6b329e32f84"
    "53d100ed20fcb15b6acbbe394a4c58cf"
    "d0efaafb434d338545f9027f503c9fa8"
    "51a3408f929d38f5bcb6da2110fff3d2"
    "cd0c13ec5f974417c4a77e3d645d1973"
    "60814fdc222a908846eeb814de5e0bdb"
    "e0323a0a4906245cc2d3ac629195e479"
    "e7c8376d8dd54ea96c56f4ea657aae08"
    "ba78252e1ca6b4c6e8dd741f4bbd8b8a"
    "703eb5664803f60e613557b986c11d9e"
    "e1f8981169d98e949b1e87e9ce5528df"
    "8ca1890dbfe6426841992d0fb054bb16"
)
_RCON = (1, 2, 4, 8, 16, 32, 64, 128, 27, 54)


def _xtime(value: int) -> int:
    return ((value << 1) ^ (0x11B if value & 0x80 else 0)) & 0xFF


def _expand_aes_key(key: bytes) -> list[bytes]:
    if len(key) != 16:
        raise ValueError("AES-128 key must be 16 bytes")
    words = [list(key[index : index + 4]) for index in range(0, 16, 4)]
    for index in range(4, 44):
        temp = words[index - 1].copy()
        if index % 4 == 0:
            temp = temp[1:] + temp[:1]
            temp = [_SBOX[value] for value in temp]
            temp[0] ^= _RCON[index // 4 - 1]
        words.append(
            [words[index - 4][column] ^ temp[column] for column in range(4)]
        )
    round_keys = []
    for round_number in range(11):
        round_keys.append(
            bytes(
                value
                for word in words[round_number * 4 : round_number * 4 + 4]
                for value in word
            )
        )
    return round_keys


def _aes_128_block(key: bytes, block: bytes) -> bytes:
    if len(block) != 16:
        raise ValueError("AES block must be 16 bytes")
    round_keys = _expand_aes_key(key)
    state = [value ^ round_keys[0][index] for index, value in enumerate(block)]
    for round_number in range(1, 11):
        state = [_SBOX[value] for value in state]
        state = [
            state[4 * ((column + row) % 4) + row]
            for column in range(4)
            for row in range(4)
        ]
        if round_number != 10:
            mixed = []
            for column in range(4):
                a0, a1, a2, a3 = state[column * 4 : column * 4 + 4]
                total = a0 ^ a1 ^ a2 ^ a3
                mixed.extend(
                    (
                        a0 ^ total ^ _xtime(a0 ^ a1),
                        a1 ^ total ^ _xtime(a1 ^ a2),
                        a2 ^ total ^ _xtime(a2 ^ a3),
                        a3 ^ total ^ _xtime(a3 ^ a0),
                    )
                )
            state = mixed
        state = [
            value ^ round_keys[round_number][index]
            for index, value in enumerate(state)
        ]
    return bytes(state)


def _raw(key: bytes, block: bytes) -> bytes:
    return _aes_128_block(key[::-1], block[::-1])


def _att(key: bytes, block: bytes) -> bytes:
    return _raw(key, block)[::-1]


def _pad16(value: str | bytes) -> bytes:
    raw = value.encode("utf-8") if isinstance(value, str) else value
    if len(raw) > 16:
        raise ValueError("credential exceeds 16 bytes")
    return raw.ljust(16, b"\x00")


def _key0(mesh_name: str, password: str) -> bytes:
    return bytes(
        left ^ right
        for left, right in zip(_pad16(mesh_name), _pad16(password), strict=True)
    )


def _login_request(key0: bytes, rand1: bytes) -> bytes:
    if len(rand1) != 8:
        raise ValueError("login challenge must be eight bytes")
    auth = _raw(_pad16(rand1), key0)
    return b"\x0c" + rand1 + auth[8:][::-1]


def _establish_session(key0: bytes, rand1: bytes, response: bytes) -> bytes:
    if len(response) != 17:
        raise ValueError("login response must be exactly 17 bytes")
    if response[0] != 0x0D:
        raise ValueError("login rejected or invalid response opcode")
    rand2 = response[1:9]
    expected = _raw(_pad16(rand2), key0)[8:][::-1]
    if not hmac.compare_digest(response[9:17], expected):
        raise ValueError("login check mismatch")
    return _att(key0, rand1 + rand2)


def _command_iv(mac_le: bytes, sequence: int) -> bytes:
    if len(mac_le) != 6 or not 0 <= sequence <= 0xFFFFFF:
        raise ValueError("invalid MAC or sequence")
    return mac_le[:4] + b"\x01" + sequence.to_bytes(3, "little")


def _build_command(sequence: int, mesh_address: int, params: bytes) -> bytes:
    if mesh_address != 0:
        raise ValueError("bounded projector profile requires mesh address zero")
    if len(params) > 10:
        raise ValueError("vendor params exceed ten bytes")
    return (
        sequence.to_bytes(3, "little")
        + b"\x00\x00"
        + mesh_address.to_bytes(2, "little")
        + b"\xf0\x11\x02"
        + params.ljust(10, b"\x00")
    )


def _encrypt_command(session_key: bytes, iv: bytes, packet: bytes) -> bytes:
    if len(packet) != 20 or len(iv) != 8:
        raise ValueError("command packet/IV has invalid length")
    result = bytearray(packet)
    chain = bytearray(_att(session_key, iv + b"\x0f" + bytes(7)))
    for index in range(15):
        chain[index] ^= result[index + 5]
    chain = bytearray(_att(session_key, chain))
    result[3:5] = chain[:2]
    counter = bytearray(16)
    counter[1:9] = iv
    stream = _att(session_key, counter)
    for index in range(15):
        result[index + 5] ^= stream[index]
    return bytes(result)


def _notify_iv(mac_le: bytes, packet: bytes) -> bytes:
    if len(mac_le) != 6 or len(packet) != 20:
        raise ValueError("notification/MAC has invalid length")
    return mac_le[:3] + packet[:5]


def _decrypt_notify(session_key: bytes, mac_le: bytes, packet: bytes) -> bytes:
    if len(packet) != 20:
        raise ValueError("notification must be exactly 20 bytes")
    iv = _notify_iv(mac_le, packet)
    result = bytearray(packet)
    counter = bytearray(16)
    counter[1:9] = iv
    stream = _att(session_key, counter)
    for index in range(13):
        result[index + 7] ^= stream[index]
    chain = bytearray(_att(session_key, iv + b"\x0d" + bytes(7)))
    for index in range(13):
        chain[index] ^= result[index + 7]
    chain = bytearray(_att(session_key, chain))
    if not hmac.compare_digest(result[5:7], chain[:2]):
        raise ValueError("notification authentication failed")
    return bytes(result)


def _vendor_body(authenticated_plaintext: bytes) -> bytes:
    if len(authenticated_plaintext) != 20:
        raise ValueError("decrypted notification must be 20 bytes")
    if authenticated_plaintext[7:10] != b"\xea\x11\x02":
        raise ValueError("unexpected response envelope or vendor ID")
    return authenticated_plaintext[10:20]


def _parse_led_state(authenticated_plaintext: bytes) -> dict[str, int | bool]:
    body = _vendor_body(authenticated_plaintext)
    if body[0] != 0x48 or body[8:] != b"\x00\x00":
        raise ValueError("invalid LED response or padding")
    names = ("red", "green", "blue", "laser", "motor", "brightness", "breathe")
    result: dict[str, int | bool] = dict(zip(names, body[1:8], strict=True))
    result["rotation_on"] = result["motor"] != 0
    result["breathing_on"] = result["breathe"] != 0
    return result


def _parse_global_config(authenticated_plaintext: bytes) -> dict[str, int]:
    body = _vendor_body(authenticated_plaintext)
    if body[:2] != b"\x44\xff":
        raise ValueError("invalid global-config response")
    names = (
        "motor",
        "brightness",
        "on_time",
        "off_time",
        "default_scene",
        "last_scene",
        "loop_time",
        "is_loop",
    )
    return dict(zip(names, body[2:10], strict=True))


def _parse_device_type(authenticated_plaintext: bytes) -> int:
    body = _vendor_body(authenticated_plaintext)
    if body[:2] != b"\x44\xfd" or body[3:] != bytes(7):
        raise ValueError("invalid device-type response or padding")
    return body[2]


def _require_supported_projector(authenticated_plaintext: bytes) -> None:
    if _parse_device_type(authenticated_plaintext) != 0x34:
        raise ValueError("not the bounded legacy projector")


def _parse_version(authenticated_plaintext: bytes) -> str:
    body = _vendor_body(authenticated_plaintext)
    if body[:2] != b"\x44\xfb":
        raise ValueError("invalid version response")
    version, separator, padding = body[2:].partition(b"\x00")
    if not version or (separator and padding.strip(b"\x00")):
        raise ValueError("empty version or nonzero bytes after NUL")
    if any(value < 0x20 or value > 0x7E for value in version):
        raise ValueError("version is not printable ASCII")
    return version.decode("ascii")


def _parse_hsv(wire_hex: str) -> dict[str, int]:
    raw = _hex(wire_hex)
    if len(raw) != 6:
        raise ValueError("HSV must be exactly six bytes")
    names = ("hue", "saturation", "value")
    limits = ((0, 360), (0, 1000), (10, 1000))
    values = [
        int.from_bytes(raw[offset : offset + 2], "big") for offset in (0, 2, 4)
    ]
    if any(not minimum <= value <= maximum for value, (minimum, maximum) in zip(values, limits, strict=True)):
        raise ValueError("HSV component outside the exact product mapping")
    return dict(zip(names, values, strict=True))


def test_aes_known_answer_from_spec() -> None:
    vector = DETAILS["aes"]["known_answer"]
    assert _aes_128_block(_hex(vector["key_hex"]), _hex(vector["plaintext_hex"])) == _hex(
        vector["ciphertext_hex"]
    )


def test_synthetic_login_and_session_vectors() -> None:
    inputs = VECTORS["inputs"]
    key0 = _key0(inputs["mesh_name_ascii"], inputs["mesh_password_ascii"])
    rand1 = _hex(inputs["rand1_hex"])
    assert key0 == _hex(inputs["key0_hex"])
    assert _login_request(key0, rand1) == _hex(VECTORS["login"]["request_hex"])
    response = _hex(VECTORS["login"]["success_response_hex"])
    assert response[9:17] == _hex(VECTORS["login"]["expected_check_hex"])
    assert _establish_session(key0, rand1, response) == _hex(
        inputs["session_key_hex"]
    )


@pytest.mark.parametrize("failure", ["short", "long", "rejected", "opcode", "check"])
def test_login_rejects_invalid_authentication_and_framing(failure: str) -> None:
    inputs = VECTORS["inputs"]
    key0 = _key0(inputs["mesh_name_ascii"], inputs["mesh_password_ascii"])
    rand1 = _hex(inputs["rand1_hex"])
    response = bytearray(_hex(VECTORS["login"]["success_response_hex"]))
    if failure == "short":
        response = response[:-1]
    elif failure == "long":
        response.append(0)
    elif failure == "rejected":
        response[0] = 0x0C
    elif failure == "opcode":
        response[0] = 0x0E
    else:
        response[-1] ^= 1
    with pytest.raises(ValueError):
        _establish_session(key0, rand1, bytes(response))


def test_command_framing_and_encryption_vector() -> None:
    vector = VECTORS["command_query_led_state"]
    inputs = VECTORS["inputs"]
    mac_le = _hex(inputs["mac_le_hex"])
    sequence = vector["sequence_decimal"]
    plaintext = _build_command(sequence, vector["mesh_address"], b"\x48")
    assert plaintext == _hex(vector["plaintext_hex"])
    iv = _command_iv(mac_le, sequence)
    assert iv == _hex(vector["iv_hex"])
    assert _encrypt_command(_hex(inputs["session_key_hex"]), iv, plaintext) == _hex(
        vector["encrypted_hex"]
    )


@pytest.mark.parametrize("params", [bytes(11), bytes(range(12))])
def test_command_rejects_oversize_params(params: bytes) -> None:
    with pytest.raises(ValueError):
        _build_command(1, 0, params)


def test_command_rejects_unvalidated_mesh_address() -> None:
    with pytest.raises(ValueError):
        _build_command(1, 0xFFFF, b"\x48")


@pytest.mark.parametrize("vector_name", ["notify_led_state", "notify_global_config", "notify_device_type"])
def test_notification_decryption_vectors(vector_name: str) -> None:
    vector = VECTORS[vector_name]
    inputs = VECTORS["inputs"]
    packet = _hex(vector["encrypted_hex"])
    mac_le = _hex(inputs["mac_le_hex"])
    assert _notify_iv(mac_le, packet) == _hex(vector["iv_hex"])
    assert _decrypt_notify(_hex(inputs["session_key_hex"]), mac_le, packet) == _hex(
        vector["authenticated_plaintext_hex"]
    )


def test_safe_led_state_and_config_parsing() -> None:
    state = _parse_led_state(_hex(VECTORS["notify_led_state"]["authenticated_plaintext_hex"]))
    assert state == VECTORS["notify_led_state"]["expected"]
    config = _parse_global_config(
        _hex(VECTORS["notify_global_config"]["authenticated_plaintext_hex"])
    )
    assert config == VECTORS["notify_global_config"]["expected"]
    assert _parse_device_type(
        _hex(VECTORS["notify_device_type"]["authenticated_plaintext_hex"])
    ) == VECTORS["notify_device_type"]["expected_device_type"]


@pytest.mark.parametrize("mutation", ["short", "long", "mac", "ciphertext"])
def test_notification_rejects_bad_framing_and_authentication(mutation: str) -> None:
    inputs = VECTORS["inputs"]
    packet = bytearray(_hex(VECTORS["notify_led_state"]["encrypted_hex"]))
    if mutation == "short":
        packet = packet[:-1]
    elif mutation == "long":
        packet.append(0)
    elif mutation == "mac":
        packet[5] ^= 1
    else:
        packet[-1] ^= 1
    with pytest.raises(ValueError):
        _decrypt_notify(_hex(inputs["session_key_hex"]), _hex(inputs["mac_le_hex"]), bytes(packet))


@pytest.mark.parametrize("mutation", ["envelope", "command", "padding", "length"])
def test_led_parser_rejects_malformed_plaintext(mutation: str) -> None:
    packet = bytearray(_hex(VECTORS["notify_led_state"]["authenticated_plaintext_hex"]))
    if mutation == "envelope":
        packet[8] ^= 1
    elif mutation == "command":
        packet[10] = 0x49
    elif mutation == "padding":
        packet[-1] = 1
    else:
        packet = packet[:-1]
    with pytest.raises(ValueError):
        _parse_led_state(bytes(packet))


def test_config_and_device_type_reject_wrong_selector_and_padding() -> None:
    config = bytearray(_hex(VECTORS["notify_global_config"]["authenticated_plaintext_hex"]))
    config[11] = 0xFE
    with pytest.raises(ValueError):
        _parse_global_config(bytes(config))
    device_type = bytearray(_hex(VECTORS["notify_device_type"]["authenticated_plaintext_hex"]))
    device_type[-1] = 1
    with pytest.raises(ValueError):
        _parse_device_type(bytes(device_type))


def test_device_type_gate_rejects_other_telink_products() -> None:
    packet = bytearray(_hex(VECTORS["notify_device_type"]["authenticated_plaintext_hex"]))
    packet[12] = 0x35
    with pytest.raises(ValueError, match="bounded legacy projector"):
        _require_supported_projector(bytes(packet))


def test_version_parser_accepts_live_shape_and_rejects_bad_ascii_and_padding() -> None:
    prefix = _hex(VECTORS["notify_device_type"]["authenticated_plaintext_hex"])[:10]
    valid = prefix + b"\x44\xfbV001.14\x00"
    assert len(valid) == 20
    assert _parse_version(valid) == "V001.14"
    with pytest.raises(ValueError):
        _parse_version(prefix + b"\x44\xfb" + bytes(8))
    with pytest.raises(ValueError):
        _parse_version(prefix + b"\x44\xfbV\xff01.14\x00")
    with pytest.raises(ValueError):
        _parse_version(prefix + b"\x44\xfbV\x00X01.14")


def test_legacy_identity_and_ota_cannot_be_executed_generically() -> None:
    assert LEGACY["device"]["integration"] == "identify_only"
    assert "company_id" not in LEGACY["device"]["identification"]["manufacturer_data"]
    assert LEGACY["device"]["discovery"]["none"]
    assert "commands" not in LEGACY and "entities" not in LEGACY
    dfu = LEGACY["features"][0]["dfu"]
    assert "endpoint" not in dfu and "command" not in dfu["enter"]
    safety = DETAILS["ota_safety"]
    assert safety["executable_entry"] is False
    assert safety["executable_upload"] is False
    assert safety["generic_button"] is False
    assert "productUUID" in safety["current_blocker"]


def test_evolve_dp24_and_theme_vectors() -> None:
    vectors = EVOLVE["protocol_details"]["synthetic_dp_vectors"]
    maximum = vectors["rgbhsv_maximum"]
    assert _parse_hsv(maximum["wire_hex"]) == maximum["expected"]
    theme = vectors["theme_space"]
    assert base64.b64decode(theme["wire_base64"], validate=True).hex() == theme["expected_decoded_hex"]


def test_evolve_negative_dp_vectors() -> None:
    vectors = EVOLVE["protocol_details"]["synthetic_dp_vectors"]["negative_cases"]
    theme_options = {
        row["dps_value"]
        for dp in EVOLVE["protocol_details"]["datapoints"]
        if dp["id"] == 58
        for row in dp["mapping"]
    }
    for vector in vectors:
        if "wire_hex" in vector:
            with pytest.raises(ValueError):
                _parse_hsv(vector["wire_hex"])
        else:
            assert vector["wire_base64"] not in theme_options


def _matches_product_key(method: dict, product_key: str) -> bool:
    for condition in method.get("response_match", []):
        assert condition["source"] == "json:productKey"
        assert condition["match"] == "exact"
        if product_key != condition["value"]:
            return False
    return True


def _select_tuya_discovery_spec(product_key: str, port: int = 6667) -> str:
    matches = []
    for spec_id, document in (
        ("blisslights-sky-lite-evolve", EVOLVE),
        ("tuya-generic-device", TUYA_GENERIC),
    ):
        for entry in document["device"]["discovery"]["methods"]:
            if entry["type"] != "udp_broadcast":
                continue
            method = entry["udp_broadcast"]
            if method["port"] == port and _matches_product_key(method, product_key):
                matches.append((spec_id, method.get("platform_fallback", False)))
    exact = [spec_id for spec_id, fallback in matches if not fallback]
    if exact:
        assert len(exact) == 1
        return exact[0]
    fallback = [spec_id for spec_id, is_fallback in matches if is_fallback]
    assert len(fallback) == 1
    return fallback[0]


def test_generic_tuya_udp_methods_are_platform_fallbacks() -> None:
    methods = {
        entry["udp_broadcast"]["port"]: entry["udp_broadcast"]
        for entry in TUYA_GENERIC["device"]["discovery"]["methods"]
        if entry["type"] == "udp_broadcast"
    }
    assert methods[6666]["platform_fallback"] is True
    assert methods[6667]["platform_fallback"] is True


def test_exact_product_key_selects_evolve_and_other_keys_reach_generic() -> None:
    assert _select_tuya_discovery_spec("jteg9ktrhbxtiicz") == "blisslights-sky-lite-evolve"
    assert _select_tuya_discovery_spec("okyhahmixunjmbca") == "tuya-generic-device"
    assert _select_tuya_discovery_spec("not-an-evolve-product") == "tuya-generic-device"


def test_legacy_provisioning_assigns_client_and_owner_steps() -> None:
    method = next(
        entry
        for entry in LEGACY["device"]["setup"]["methods"]
        if entry["type"] == "ble_provisioning"
    )
    mesh_index = next(
        index
        for index, step in enumerate(method["steps"])
        if "replace the factory/old mesh record" in step["action"]
    )
    assert method["steps"][mesh_index]["actor"] == "client"
    credential_step = method["steps"][mesh_index + 1]
    assert "Export or record" in credential_step["action"]
    assert credential_step["actor"] == "user"


def test_evolve_is_exact_product_and_scopes_tuya_references() -> None:
    assert EVOLVE["device"]["integration"] == "identify_only"
    assert "commands" not in EVOLVE and "entities" not in EVOLVE
    assert len(EVOLVE["device"]["variants"]) == 1
    assert EVOLVE["device"]["variants"][0]["identification"]["product_id"] == "jteg9ktrhbxtiicz"
    method = EVOLVE["device"]["discovery"]["methods"][0]["udp_broadcast"]
    assert method["response_match"] == [
        {
            "source": "json:productKey",
            "match": "exact",
            "value": "jteg9ktrhbxtiicz",
            "description": "The only BlissLights product mapping covered by this spec; all other productKeys fall back to generic Tuya or another exact-product spec.",
        }
    ]
    transport = EVOLVE["protocol_details"]["tuya_transport"]
    assert transport["reference_spec"] == "tuya-generic-device"
    assert transport["reference_scope"] == "discovery_only"
    assert transport["external_transport_references"] == ["tinytuya", "tuya-local"]
    assert transport["protocol_version"] == "3.5"
    exclusivity = EVOLVE["device"]["pairing"]["exclusivity"]
    assert exclusivity["single_connection"] == "unknown"
    assert exclusivity["recovery"].startswith("Close BlissHome")
    assert {dp["id"] for dp in EVOLVE["protocol_details"]["datapoints"]} == {
        20,
        52,
        24,
        26,
        53,
        54,
        51,
        60,
        62,
        58,
        42,
    }
