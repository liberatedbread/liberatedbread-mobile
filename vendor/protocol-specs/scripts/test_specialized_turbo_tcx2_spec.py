"""Independent synthetic TCX2 owner-key, identity, and session checks.

PyYAML only loads the document. AES-128, CTR, CRC, owner wrapping, and all
validation are transcribed with the Python standard library; no project or
community protocol implementation and no third-party cryptography is imported.
"""

from __future__ import annotations

import base64
import binascii
import re
import string
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs/devices/specialized-turbo-tcx2.yaml"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
TEXT = SPEC_PATH.read_text(encoding="utf-8")
DETAILS = SPEC["protocol_details"]
VECTORS = DETAILS["test_vectors"]
OWNER = VECTORS["owner_key"]
SESSION = VECTORS["session"]
RAW_KEY = bytes.fromhex(OWNER["raw_key_hex"])
TEST_WRAPPING_KEY = bytes.fromhex(OWNER["test_only_wrapping_key_hex"])
WRAPPING_IV = bytes.fromhex(OWNER["wrapping_iv_hex"])
SESSION_IV = bytes.fromhex(SESSION["session_iv_hex"])
REQUEST_SERVICE = "00000001-3731-3032-494d-484f42525554"
REQUEST_NOTIFY = "00000011-3731-3032-494d-484f42525554"
REQUEST_WRITE = "00000021-3731-3032-494d-484f42525554"


class RejectedFrame(ValueError):
    pass


def gf_mul(left: int, right: int) -> int:
    result = 0
    for _ in range(8):
        if right & 1:
            result ^= left
        left = ((left << 1) ^ 0x11B) & 0xFF if left & 0x80 else (left << 1) & 0xFF
        right >>= 1
    return result


def gf_pow(value: int, exponent: int) -> int:
    result = 1
    while exponent:
        if exponent & 1:
            result = gf_mul(result, value)
        value = gf_mul(value, value)
        exponent >>= 1
    return result


def rotate_byte(value: int, count: int) -> int:
    return ((value << count) | (value >> (8 - count))) & 0xFF


SBOX = []
for _x in range(256):
    inverse = gf_pow(_x, 254) if _x else 0
    SBOX.append(
        inverse
        ^ rotate_byte(inverse, 1)
        ^ rotate_byte(inverse, 2)
        ^ rotate_byte(inverse, 3)
        ^ rotate_byte(inverse, 4)
        ^ 0x63
    )


def aes_round_keys(key: bytes) -> list[list[int]]:
    if len(key) != 16:
        raise ValueError("AES-128 needs a 16-byte key")
    words = [list(key[index : index + 4]) for index in range(0, 16, 4)]
    rcon = 1
    for index in range(4, 44):
        temp = words[index - 1][:]
        if index % 4 == 0:
            temp = [SBOX[value] for value in temp[1:] + temp[:1]]
            temp[0] ^= rcon
            rcon = gf_mul(rcon, 2)
        words.append([a ^ b for a, b in zip(words[index - 4], temp, strict=True)])
    return words


def add_round_key(state: list[int], words: list[list[int]], round_number: int) -> None:
    for column in range(4):
        for row in range(4):
            state[4 * column + row] ^= words[4 * round_number + column][row]


def mix_columns(state: list[int]) -> None:
    for column in range(4):
        a = state[4 * column : 4 * column + 4]
        state[4 * column : 4 * column + 4] = [
            gf_mul(a[0], 2) ^ gf_mul(a[1], 3) ^ a[2] ^ a[3],
            a[0] ^ gf_mul(a[1], 2) ^ gf_mul(a[2], 3) ^ a[3],
            a[0] ^ a[1] ^ gf_mul(a[2], 2) ^ gf_mul(a[3], 3),
            gf_mul(a[0], 3) ^ a[1] ^ a[2] ^ gf_mul(a[3], 2),
        ]


def aes_encrypt_block(key: bytes, block: bytes) -> bytes:
    if len(block) != 16:
        raise ValueError("AES block must be 16 bytes")
    words = aes_round_keys(key)
    state = list(block)
    add_round_key(state, words, 0)
    for round_number in range(1, 11):
        state = [SBOX[value] for value in state]
        shifted = [0] * 16
        for column in range(4):
            for row in range(4):
                shifted[4 * column + row] = state[4 * ((column + row) % 4) + row]
        state = shifted
        if round_number != 10:
            mix_columns(state)
        add_round_key(state, words, round_number)
    return bytes(state)


def aes_ctr(key: bytes, iv: bytes, data: bytes) -> bytes:
    if len(key) != 16 or len(iv) != 16:
        raise ValueError("AES-128-CTR needs 16-byte key and IV")
    initial_counter = int.from_bytes(iv, "big")
    result = bytearray()
    for block_index, offset in enumerate(range(0, len(data), 16)):
        counter = (initial_counter + block_index) % (1 << 128)
        stream = aes_encrypt_block(key, counter.to_bytes(16, "big"))
        chunk = data[offset : offset + 16]
        result.extend(a ^ b for a, b in zip(chunk, stream, strict=False))
    return bytes(result)


def parse_raw_key(raw: bytes | bytearray | str) -> bytes:
    if isinstance(raw, str):
        if len(raw) != 32 or any(character not in string.hexdigits for character in raw):
            raise ValueError("raw key must be exactly 32 hexadecimal characters")
        decoded = bytes.fromhex(raw)
    elif isinstance(raw, (bytes, bytearray)):
        decoded = bytes(raw)
    else:
        raise ValueError("raw key must be bytes or hexadecimal text")
    if len(decoded) != 16:
        raise ValueError("raw key must be exactly 16 bytes")
    return decoded


def wrap_owner_key(raw: bytes, wrapping_key: bytes, wrapping_iv: bytes) -> str:
    raw = parse_raw_key(raw)
    if len(wrapping_key) != 16 or len(wrapping_iv) != 16:
        raise ValueError("test wrapping key and IV must be 16 bytes")
    encrypted_hex = aes_ctr(wrapping_key, wrapping_iv, raw.hex().encode("ascii"))
    return base64.b64encode(wrapping_iv + encrypted_hex).decode("ascii")


def unwrap_owner_key(wrapped: str, wrapping_key: bytes) -> bytes:
    if len(wrapped) != 64:
        raise ValueError("wrapped key must be exactly 64 characters")
    try:
        decoded = base64.b64decode(wrapped, validate=True)
    except (ValueError, binascii.Error):
        raise ValueError("wrapped key must be valid base64") from None
    if len(decoded) != 48:
        raise ValueError("wrapped key must decode to exactly 48 bytes")
    decrypted = aes_ctr(wrapping_key, decoded[:16], decoded[16:])
    try:
        text = decrypted.decode("ascii")
    except UnicodeDecodeError:
        raise ValueError("wrapped key did not decrypt to ASCII hexadecimal") from None
    if len(text) != 32 or any(character not in string.hexdigits for character in text):
        raise ValueError("wrapped key did not decrypt to ASCII hexadecimal")
    return parse_raw_key(text)


def canonical_hmi_id(hmi_hardware: str, hmi_serial: str) -> str:
    if not isinstance(hmi_hardware, str) or not isinstance(hmi_serial, str):
        raise ValueError("hmi_id components must be text")
    if not hmi_hardware or not hmi_serial or ":" in hmi_hardware or ":" in hmi_serial:
        raise ValueError("hmi_id components must be nonempty and colon-free")
    return hmi_hardware + ":" + hmi_serial


def load_owner_export(record: dict, wrapping_key: bytes) -> tuple[bytes, dict]:
    forbidden = {"session_iv", "access_token", "refresh_token", "password"}
    if forbidden & record.keys():
        raise ValueError("session and account secrets are not durable export fields")
    identifiers = {}
    for name in ("address", "hmi_hardware", "hmi_serial"):
        value = record.get(name)
        if not isinstance(value, str) or not value:
            raise ValueError(f"missing owner identifier: {name}")
        identifiers[name] = value
    identifiers["hmi_id"] = canonical_hmi_id(
        identifiers["hmi_hardware"], identifiers["hmi_serial"]
    )
    if "hmi_id" in record and record["hmi_id"] != identifiers["hmi_id"]:
        raise ValueError("owner hmi_id does not match its components")
    key_forms = [name for name in ("wrapped_key", "raw_key") if name in record]
    if len(key_forms) != 1:
        raise ValueError("exactly one owner key form is required")
    if key_forms[0] == "wrapped_key":
        raw = unwrap_owner_key(record["wrapped_key"], wrapping_key)
    else:
        raw = parse_raw_key(record["raw_key"])
    return raw, identifiers


def crc16(payload: bytes) -> int:
    return binascii.crc_hqx(payload, 0xFFFF)


def frame(payload: bytes) -> bytes:
    if len(payload) > 18:
        raise ValueError("TCX2 payload cannot exceed 18 bytes")
    plaintext = payload.ljust(18, b"\x00")
    return plaintext + crc16(plaintext).to_bytes(2, "little")


def is_cleartext(packet: bytes) -> bool:
    return bool(packet) and (packet[0] == 0x0A or packet[:2] == b"\xf8\xff")


def crypt_session_frame(owner_key: bytes, session_iv: bytes, packet: bytes) -> bytes:
    if len(owner_key) != 16 or len(session_iv) != 16:
        raise ValueError("session key and IV must be exactly 16 bytes")
    if packet == b"\x0a":
        return packet
    if len(packet) != 20:
        raise ValueError("TCX2 packet must be exactly 20 bytes")
    if is_cleartext(packet):
        return packet
    return packet[:2] + aes_ctr(owner_key, session_iv, packet[2:18]) + packet[18:]


def validate_plaintext_frame(plaintext: bytes) -> bytes:
    if len(plaintext) != 20:
        raise ValueError("TCX2 packet must be exactly 20 bytes")
    if int.from_bytes(plaintext[18:], "little") != crc16(plaintext[:18]):
        raise ValueError("TCX2 CRC mismatch")
    if plaintext[:2] == b"\xf8\xff":
        raise RejectedFrame("TCX2 NAK response")
    return plaintext[:18]


def decode_clear_frame(packet: bytes) -> bytes:
    if packet == b"\x0a":
        raise RejectedFrame("bare TCX negative acknowledgment")
    if not is_cleartext(packet):
        raise ValueError("expected a cleartext TCX2 control or NAK frame")
    return validate_plaintext_frame(packet)


def decode_session_frame(owner_key: bytes, session_iv: bytes, packet: bytes) -> bytes:
    if packet == b"\x0a":
        raise RejectedFrame("bare TCX negative acknowledgment")
    plaintext = crypt_session_frame(owner_key, session_iv, packet)
    return validate_plaintext_frame(plaintext)


def parse_iv_response(packet: bytes) -> bytes:
    payload = decode_clear_frame(packet)
    if payload[:2] != b"\x0a\x00":
        raise ValueError("fresh-IV response must use wire ID 0x0A00")
    iv = payload[2:18]
    if len(iv) != 16:
        raise ValueError("fresh IV must be exactly 16 bytes")
    return iv


def parse_advertisement(local_name: str, manufacturer_data: dict[int, bytes]) -> dict:
    identity = DETAILS["identity"]
    if not re.fullmatch(identity["local_name_regex"], local_name):
        raise ValueError("not an accepted Specialized local name")
    payload = manufacturer_data.get(identity["company_id"])
    if payload is None or len(payload) != identity["manufacturer_payload_length"]:
        raise ValueError("TCX2 needs an exact 10-byte Nordic record")
    hardware = ".".join(chr(value) for value in payload[4:7])
    allowed = {
        version
        for versions in identity["tcx2_hmi_hardware"].values()
        for version in versions
    }
    if hardware not in allowed:
        raise ValueError("HMI hardware is not in the TCX2 allowlist")
    serial = str(int.from_bytes(payload[:4], "little"))
    return {
        "hmi_hardware": hardware,
        "hmi_serial": serial,
        "hmi_id": canonical_hmi_id(hardware, serial),
    }


def connected_layout_is_tcx2(uuids: set[str]) -> bool:
    return {REQUEST_SERVICE, REQUEST_NOTIFY, REQUEST_WRITE} <= uuids


def verify_owner_record(
    local_name: str,
    manufacturer_data: dict[int, bytes],
    connected_uuids: set[str],
    owner_record: dict,
) -> dict:
    parsed = parse_advertisement(local_name, manufacturer_data)
    if not connected_layout_is_tcx2(connected_uuids):
        raise ValueError("connected TCX2 request endpoints are incomplete")
    owner_hmi_id = canonical_hmi_id(
        owner_record.get("hmi_hardware"), owner_record.get("hmi_serial")
    )
    if parsed["hmi_id"] != owner_hmi_id:
        raise ValueError("owner record hmi_id does not match the advertisement")
    return parsed


def test_aes128_fips197_and_crc_standard_vectors() -> None:
    vector = VECTORS["aes_128_block"]
    encrypted = aes_encrypt_block(
        bytes.fromhex(vector["key_hex"]), bytes.fromhex(vector["plaintext_hex"])
    )
    assert encrypted.hex() == vector["ciphertext_hex"]
    crc_vector = VECTORS["crc16_ccitt_false"]
    assert crc16(crc_vector["input_ascii"].encode("ascii")) == int(crc_vector["expected"], 0)


def test_synthetic_owner_wrapper_exact_vector_and_raw_alternative() -> None:
    wrapped = wrap_owner_key(RAW_KEY, TEST_WRAPPING_KEY, WRAPPING_IV)
    assert wrapped == OWNER["wrapped_key_base64"]
    decoded = base64.b64decode(wrapped, validate=True)
    assert decoded.hex() == OWNER["wrapped_decoded_hex"]
    assert decoded[16:].hex() == OWNER["wrapped_ciphertext_hex"]
    assert unwrap_owner_key(wrapped, TEST_WRAPPING_KEY) == RAW_KEY
    assert parse_raw_key(OWNER["raw_key_hex"]) == RAW_KEY
    raw, identifiers = load_owner_export(OWNER["synthetic_export"], TEST_WRAPPING_KEY)
    assert raw == RAW_KEY
    assert identifiers == {
        "address": "02:00:00:00:00:01",
        "hmi_hardware": "B.4.3",
        "hmi_serial": "123456789",
        "hmi_id": "B.4.3:123456789",
    }
    raw_record = dict(OWNER["synthetic_export"])
    del raw_record["wrapped_key"]
    raw_record["raw_key"] = RAW_KEY.hex()
    assert load_owner_export(raw_record, TEST_WRAPPING_KEY)[0] == RAW_KEY


@pytest.mark.parametrize(
    "wrapped",
    [
        "",
        "A" * 63,
        "A" * 65,
        "!" * 64,
        base64.b64encode(bytes(47)).decode("ascii"),
    ],
)
def test_owner_wrapper_rejects_bad_encoding_and_lengths(wrapped: str) -> None:
    with pytest.raises(ValueError):
        unwrap_owner_key(wrapped, TEST_WRAPPING_KEY)


def test_owner_wrapper_rejects_wrong_wrapper_and_nonhex_plaintext() -> None:
    with pytest.raises(ValueError):
        unwrap_owner_key(OWNER["wrapped_key_base64"], bytes(16))
    nonhex = base64.b64encode(
        WRAPPING_IV + aes_ctr(TEST_WRAPPING_KEY, WRAPPING_IV, b"!" * 32)
    ).decode("ascii")
    with pytest.raises(ValueError, match="ASCII hexadecimal"):
        unwrap_owner_key(nonhex, TEST_WRAPPING_KEY)


@pytest.mark.parametrize("raw", [bytes(15), bytes(17), "00" * 15, "00" * 17, "zz" * 16])
def test_raw_owner_key_rejects_bad_lengths_and_hex(raw: bytes | str) -> None:
    with pytest.raises(ValueError):
        parse_raw_key(raw)


@pytest.mark.parametrize("secret_field", ["session_iv", "access_token", "refresh_token", "password"])
def test_owner_export_rejects_nondurable_secrets(secret_field: str) -> None:
    record = dict(OWNER["synthetic_export"])
    record[secret_field] = "synthetic-nonsecret-placeholder"
    with pytest.raises(ValueError, match="not durable"):
        load_owner_export(record, TEST_WRAPPING_KEY)


def test_owner_export_rejects_missing_ids_and_ambiguous_keys() -> None:
    for name in ("address", "hmi_hardware", "hmi_serial"):
        record = dict(OWNER["synthetic_export"])
        del record[name]
        with pytest.raises(ValueError, match="missing owner identifier"):
            load_owner_export(record, TEST_WRAPPING_KEY)
    both = dict(OWNER["synthetic_export"], raw_key=RAW_KEY.hex())
    with pytest.raises(ValueError, match="exactly one"):
        load_owner_export(both, TEST_WRAPPING_KEY)
    neither = dict(OWNER["synthetic_export"])
    del neither["wrapped_key"]
    with pytest.raises(ValueError, match="exactly one"):
        load_owner_export(neither, TEST_WRAPPING_KEY)


def test_cli_mapping_is_not_cloud_field_renaming() -> None:
    mapping = DETAILS["owner_export"]["cloud_field_mapping"]
    assert mapping["key"] == "wrapped_key"
    assert mapping["hmiHW"] == "hmi_hardware"
    assert mapping["hmiSN"] == "hmi_serial"
    assert "separately" in mapping["address"]
    assert set(OWNER["synthetic_export"]) == {
        "address",
        "hmi_hardware",
        "hmi_serial",
        "wrapped_key",
    }


def test_synthetic_advertisement_and_every_tcx2_hmi_version() -> None:
    identity = DETAILS["identity"]
    vector = identity["synthetic_advertisement"]
    uuids = {REQUEST_SERVICE, REQUEST_NOTIFY, REQUEST_WRITE}
    parsed = verify_owner_record(
        vector["local_name"],
        {89: bytes.fromhex(vector["payload_hex"])},
        uuids,
        OWNER["synthetic_export"],
    )
    assert parsed == {
        "hmi_hardware": vector["hmi_hardware"],
        "hmi_serial": vector["hmi_serial"],
        "hmi_id": vector["hmi_id"],
    }
    for family, versions in identity["tcx2_hmi_hardware"].items():
        for version in versions:
            payload = bytes.fromhex(vector["payload_hex"])
            payload = payload[:4] + version.replace(".", "").encode("ascii") + payload[7:]
            assert parse_advertisement("SPECIALIZED", {89: payload})["hmi_hardware"] == version
        assert family in {"TCU2", "TCDw2"}
    assert connected_layout_is_tcx2(uuids)
    assert not connected_layout_is_tcx2({REQUEST_SERVICE, REQUEST_NOTIFY})


@pytest.mark.parametrize("local_name", ["SPECIALIZED", "WSBC000000001S", "000000001S"])
def test_public_name_forms_require_compound_owner_verification(local_name: str) -> None:
    payload = bytes.fromhex(DETAILS["identity"]["synthetic_advertisement"]["payload_hex"])
    uuids = {REQUEST_SERVICE, REQUEST_NOTIFY, REQUEST_WRITE}
    parsed = verify_owner_record(local_name, {89: payload}, uuids, OWNER["synthetic_export"])
    assert parsed["hmi_id"] == "B.4.3:123456789"


def test_manual_selection_has_no_executable_advertisement_matcher() -> None:
    identification = SPEC["device"]["identification"]
    discovery = SPEC["device"]["discovery"]
    assert set(identification) == {"notes"}
    assert "methods" not in discovery
    assert "Manual exact-profile selection" in discovery["none"]
    assert discovery["identity"]["stable_keys"] == ["hmi_id"]
    assert DETAILS["identity"]["automatic_catalogue_matcher"] is False
    assert DETAILS["identity"]["manual_selection_required"] is True
    assert DETAILS["consumer_limitations"]["automatic_model_identity"] is False
    assert DETAILS["consumer_limitations"]["manual_selection_required"] is True
    assert DETAILS["identity"]["service_uuid_alone_is_identity"] is False


def test_name_only_and_service_only_never_verify_owner_record() -> None:
    uuids = {REQUEST_SERVICE, REQUEST_NOTIFY, REQUEST_WRITE}
    cases = (
        ("SPECIALIZED", {}, set()),
        ("Unrelated", {}, uuids),
        ("SPECIALIZED", {}, uuids),
    )
    for local_name, manufacturer_data, connected_uuids in cases:
        with pytest.raises(ValueError):
            verify_owner_record(
                local_name,
                manufacturer_data,
                connected_uuids,
                OWNER["synthetic_export"],
            )


def test_identity_rejects_bad_names_lengths_and_other_generations() -> None:
    payload = bytes.fromhex(DETAILS["identity"]["synthetic_advertisement"]["payload_hex"])
    with pytest.raises(ValueError):
        parse_advertisement("Unrelated", {89: payload})
    with pytest.raises(ValueError):
        parse_advertisement("SPECIALIZED", {})
    for bad_payload in (payload[:-1], payload + b"\x00"):
        with pytest.raises(ValueError):
            parse_advertisement("SPECIALIZED", {89: bad_payload})
    for version in ("A.6.3", "A.7.0", "A.D.0", "A.1.0", "Z.9.9"):
        other = payload[:4] + version.replace(".", "").encode("ascii") + payload[7:]
        with pytest.raises(ValueError, match="allowlist"):
            parse_advertisement("SPECIALIZED", {89: other})


def test_compound_verification_requires_connected_endpoints() -> None:
    vector = DETAILS["identity"]["synthetic_advertisement"]
    manufacturer_data = {89: bytes.fromhex(vector["payload_hex"])}
    with pytest.raises(ValueError, match="endpoints"):
        verify_owner_record(
            vector["local_name"],
            manufacturer_data,
            {REQUEST_SERVICE, REQUEST_NOTIFY},
            OWNER["synthetic_export"],
        )


def test_hmi_id_is_canonical_and_same_hardware_serials_are_not_interchangeable() -> None:
    vector = DETAILS["identity"]["synthetic_advertisement"]
    first = OWNER["synthetic_export"]
    second = dict(first, hmi_serial="123456790")
    first_id = canonical_hmi_id(first["hmi_hardware"], first["hmi_serial"])
    second_id = canonical_hmi_id(second["hmi_hardware"], second["hmi_serial"])
    assert first["hmi_hardware"] == second["hmi_hardware"] == "B.4.3"
    assert first_id == "B.4.3:123456789"
    assert second_id == "B.4.3:123456790"
    assert first_id != second_id
    with pytest.raises(ValueError, match="hmi_id does not match"):
        verify_owner_record(
            vector["local_name"],
            {89: bytes.fromhex(vector["payload_hex"])},
            {REQUEST_SERVICE, REQUEST_NOTIFY, REQUEST_WRITE},
            second,
        )
    with pytest.raises(ValueError, match="does not match its components"):
        load_owner_export(dict(first, hmi_id=second_id), TEST_WRAPPING_KEY)
    identity = DETAILS["identity"]["hmi_id"]
    assert identity["sole_stable_key"] is True
    assert identity["component_fallback"] is False
    assert identity["collision_resistance"].startswith("Unknown")


def test_fresh_iv_request_and_response_exact_frames() -> None:
    request = bytes.fromhex(SESSION["iv_request_frame_hex"])
    response = bytes.fromhex(SESSION["iv_response_frame_hex"])
    assert frame(bytes.fromhex("0a0000")) == request
    assert crypt_session_frame(RAW_KEY, SESSION_IV, request) == request
    assert decode_session_frame(RAW_KEY, SESSION_IV, request) == bytes.fromhex("0a00") + bytes(16)
    assert parse_iv_response(response) == SESSION_IV
    assert len(parse_iv_response(response)) == 16
    assert "session_iv" not in OWNER["synthetic_export"]


def test_fresh_iv_rejects_wrong_header_crc_nak_and_lengths() -> None:
    wrong_header = bytes.fromhex(SESSION["protocol_revision_clear_frame_hex"])
    with pytest.raises(ValueError, match="0x0A00"):
        parse_iv_response(wrong_header)
    response = bytes.fromhex(SESSION["iv_response_frame_hex"])
    bad_crc = response[:-1] + bytes([response[-1] ^ 1])
    with pytest.raises(ValueError, match="CRC"):
        parse_iv_response(bad_crc)
    with pytest.raises(RejectedFrame):
        parse_iv_response(bytes.fromhex(SESSION["nak_frame_hex"]))
    with pytest.raises(RejectedFrame):
        parse_iv_response(b"\x0a")
    for bad in (response[:-1], response + b"\x00", b""):
        with pytest.raises(ValueError):
            parse_iv_response(bad)


def test_encrypted_session_exact_vector_and_clear_regions() -> None:
    plaintext = bytes.fromhex(SESSION["plaintext_frame_hex"])
    encrypted = bytes.fromhex(SESSION["encrypted_frame_hex"])
    assert crypt_session_frame(RAW_KEY, SESSION_IV, plaintext) == encrypted
    assert encrypted[2:18].hex() == SESSION["body_ciphertext_hex"]
    assert encrypted[:2] == plaintext[:2]
    assert encrypted[18:] == plaintext[18:]
    assert crypt_session_frame(RAW_KEY, SESSION_IV, encrypted) == plaintext
    assert decode_session_frame(RAW_KEY, SESSION_IV, encrypted) == plaintext[:18]
    assert crypt_session_frame(RAW_KEY, SESSION_IV, plaintext) == encrypted


def test_session_rejects_wrong_key_iv_crc_and_lengths() -> None:
    encrypted = bytes.fromhex(SESSION["encrypted_frame_hex"])
    wrong_key = bytes([RAW_KEY[0] ^ 1]) + RAW_KEY[1:]
    wrong_iv = bytes([SESSION_IV[0] ^ 1]) + SESSION_IV[1:]
    with pytest.raises(ValueError, match="CRC"):
        decode_session_frame(wrong_key, SESSION_IV, encrypted)
    with pytest.raises(ValueError, match="CRC"):
        decode_session_frame(RAW_KEY, wrong_iv, encrypted)
    bad_crc = encrypted[:-1] + bytes([encrypted[-1] ^ 1])
    with pytest.raises(ValueError, match="CRC"):
        decode_session_frame(RAW_KEY, SESSION_IV, bad_crc)
    for bad in (encrypted[:-1], encrypted + b"\x00"):
        with pytest.raises(ValueError, match="20 bytes"):
            decode_session_frame(RAW_KEY, SESSION_IV, bad)
    with pytest.raises(ValueError, match="18 bytes"):
        frame(bytes(19))
    with pytest.raises(ValueError, match="16 bytes"):
        crypt_session_frame(bytes(15), SESSION_IV, encrypted)
    with pytest.raises(ValueError, match="16 bytes"):
        crypt_session_frame(RAW_KEY, bytes(15), encrypted)


def test_revision_control_and_naks_stay_clear_and_nak_is_not_data() -> None:
    revision = bytes.fromhex(SESSION["protocol_revision_clear_frame_hex"])
    nak = bytes.fromhex(SESSION["nak_frame_hex"])
    assert crypt_session_frame(RAW_KEY, SESSION_IV, revision) == revision
    assert decode_session_frame(RAW_KEY, SESSION_IV, revision) == revision[:18]
    assert crypt_session_frame(RAW_KEY, SESSION_IV, nak) == nak
    with pytest.raises(RejectedFrame, match="NAK"):
        decode_session_frame(RAW_KEY, SESSION_IV, nak)
    with pytest.raises(RejectedFrame):
        decode_session_frame(RAW_KEY, SESSION_IV, b"\x0a")


def test_offline_runtime_initial_cloud_and_replay_boundaries() -> None:
    export = DETAILS["owner_export"]
    assert "no cloud client" in export["offline_runtime"]
    assert "Cloud/account-dependent" in export["initial_key_acquisition"]
    assert export["fresh_enrollment"].startswith("Unproven")
    assert "not rekeying" in export["replay_semantics"]
    assert SPEC["cloud"]["required"] is False
    assert SPEC["cloud"]["egress"][0]["when_blocked"]["impact"] == "degraded"
    assert SPEC["local_access"]["status"] == "native"
    methods = SPEC["device"]["setup"]["methods"]
    assert [method["role"] for method in methods] == ["primary", "alternative"]
    assert methods[0]["type"] == "ble_direct"
    assert methods[1]["type"] == "cloud_account"


def test_identify_only_has_no_executable_control_surface() -> None:
    assert SPEC["device"]["integration"] == "identify_only"
    assert SPEC["device"]["testing"]["status"] == "untested"
    for key in ("commands", "entities", "features", "initialization"):
        assert key not in SPEC
    assert len(SPEC["services"]) == 1
    service = SPEC["services"][0]
    assert service["uuid"] == REQUEST_SERVICE
    assert {char["uuid"] for char in service["characteristics"]} == {
        REQUEST_NOTIFY,
        REQUEST_WRITE,
    }
    assert all("commands" not in char for char in service["characteristics"])
    assert "00000023-3731-3032-494d-484f42525554" not in TEXT
    assert set(DETAILS["omitted_surfaces"]) == {
        "telemetry_and_ride_logs",
        "settings_and_actuation",
        "can_auth_and_rekey",
        "firmware_and_cache_extraction",
        "other_generations",
    }


def test_synthetic_privacy_and_public_documentation_boundaries() -> None:
    assert OWNER["synthetic_export"]["address"] == "02:00:00:00:00:01"
    assert OWNER["synthetic_export"]["hmi_serial"] == "123456789"
    assert TEST_WRAPPING_KEY != RAW_KEY
    provenance = " ".join(VECTORS["provenance"].split())
    assert "test-only wrapping key is NOT the app wrapping constant" in provenance
    assert "session_iv" not in DETAILS["owner_export"]["fields"]
    assert DETAILS["owner_export"]["excluded_durable_fields"][0] == "session_iv"
    urls = {entry["kind"]: entry for entry in SPEC["helpful_urls"]}
    assert "2022 Turbo Vado" in urls["manual"]["description"]
    assert "Mission Control" in urls["vendor_support"]["title"]
    assert urls["manual"]["url"].startswith("https://media.specialized.com/")
    assert urls["vendor_support"]["url"].startswith("https://media.specialized.com/")
    assert "4ca99f1a13e603e1d1e46dfe1aeb8bb6fc9eaa10" in urls["implementation"]["url"]
