"""Synthetic offline checks for Joule's variable-length key framing."""

import base64
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "joule-sous-vide.yaml"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def submit_key(spec: dict) -> dict:
    return spec["protocol_details"]["message_encodings"]["submit_key"]


def encode_varint(value: int) -> bytes:
    if value < 0:
        raise ValueError("protobuf lengths are unsigned")
    encoded = bytearray()
    while value >= 0x80:
        encoded.append((value & 0x7F) | 0x80)
        value >>= 7
    encoded.append(value)
    return bytes(encoded)


def read_varint(frame: bytes, offset: int) -> tuple[int, int]:
    value = 0
    shift = 0
    while True:
        octet = frame[offset]
        offset += 1
        value |= (octet & 0x7F) << shift
        if not octet & 0x80:
            return value, offset
        shift += 7
        if shift > 63:
            raise ValueError("unterminated or oversized varint")


def encode_submit_key(key: bytes, handle: int = 1) -> bytes:
    """Transcribe message_encodings.submit_key.encoding."""
    if not key:
        raise ValueError("K is non-empty")
    secret_field = b"\x0a" + encode_varint(len(key)) + key
    return (
        b"\x0d"
        + handle.to_bytes(4, "little")
        + b"\x2a\x00\x32\x00\x92\x08"
        + encode_varint(len(secret_field))
        + secret_field
    )


def decode_submit_key(frame: bytes) -> tuple[int, bytes]:
    """Independently split the nested lengths without using the encoder."""
    assert frame[0] == 0x0D
    handle = int.from_bytes(frame[1:5], "little")
    assert frame[5:11] == b"\x2a\x00\x32\x00\x92\x08"
    body_length, offset = read_varint(frame, 11)
    body_end = offset + body_length
    assert body_end == len(frame)
    assert frame[offset] == 0x0A
    key_length, key_offset = read_varint(frame, offset + 1)
    assert key_offset + key_length == body_end
    return handle, frame[key_offset:body_end]


def synthetic_key(length: int) -> bytes:
    return bytes((index * 29 + length) % 256 for index in range(length))


def test_submit_key_is_documentary_and_has_no_fixed_length_command(
    spec: dict, submit_key: dict
) -> None:
    commands = {
        name
        for service in spec["services"]
        for characteristic in service.get("characteristics", [])
        for name in characteristic.get("commands", {})
    }
    assert "submit_key" not in commands
    assert submit_key["documentary_only"] is True
    assert submit_key["executable"] is False
    assert "nested" in submit_key["executable_template_omitted_reason"]
    assert "16-byte" in submit_key["executable_template_omitted_reason"]
    assert "no established fixed production length" in submit_key["encoding"]["n"]
    assert submit_key["encoding"]["secret_field_length"] == (
        "1 + varint_length(n) + n"
    )


def test_enrollment_exception_cannot_be_erased_by_reconnect_rule(spec: dict) -> None:
    catalogue = spec["protocol_details"]["message_catalogue"]
    order = catalogue["authorization_order"]
    assert order["already_paired_reconnect"] == [
        "submit_key(K)",
        "submit_key_reply result 0",
        "ordinary requests",
    ]
    assert order["enrollment_exception"] == [
        "start_key_exchange",
        "start_key_exchange_reply containing K",
        "submit_key(K)",
        "submit_key_reply result 0",
        "ordinary requests",
    ]
    assert order["enrollment_exception"][0] != order["already_paired_reconnect"][0]
    assert "must not be rejected by the reconnect rule" in order["scope"]

    pairing = catalogue["pairing_and_identity"]
    assert "enrollment exception" in pairing["120/121"]
    assert "reply containing K" in pairing["120/121"]
    assert "only message allowed before authorisation" not in pairing["130/131"]
    assert "first on already-paired reconnections" in pairing["130/131"]

    device_notes = spec["device"]["notes"]
    pairing_notes = spec["device"]["pairing"]["notes"]
    initialization = spec["initialization"][1]["description"]
    for section in (device_notes, pairing_notes, initialization):
        assert "enrollment" in section
        assert "start_key_exchange" in section
        assert "already-paired reconnect" in section
    assert "first message on every connection" not in device_notes
    assert "only message the recovered vendor router" not in pairing_notes
    assert "accepts nothing else" not in initialization

    unknowns = " ".join(spec["remaining_unknowns"])
    assert "refuses everything before submit_key" not in unknowns
    assert "fresh-enrollment start_key_exchange -> reply containing K" in unknowns


def test_known_16_byte_vector_is_only_a_special_case(
    spec: dict, submit_key: dict
) -> None:
    key = bytes(range(16))
    expected = (
        "0d 01 00 00 00 2a 00 32 00 92 08 12 0a 10 "
        "00 01 02 03 04 05 06 07 08 09 0a 0b 0c 0d 0e 0f"
    )
    assert encode_submit_key(key).hex(" ") == expected
    assert expected in spec["protocol_details"]["test_vectors"]["submit_key"]
    assert "special case only" in spec["protocol_details"]["test_vectors"]["submit_key"]
    assert submit_key["encoding"]["worked_boundaries"][0].startswith("n=16:")


def test_one_byte_and_varint_boundary_frames() -> None:
    assert encode_submit_key(b"\x5a").hex(" ") == (
        "0d 01 00 00 00 2a 00 32 00 92 08 03 0a 01 5a"
    )

    key_127 = bytes(127)
    frame_127 = encode_submit_key(key_127)
    assert frame_127[:15].hex(" ") == (
        "0d 01 00 00 00 2a 00 32 00 92 08 81 01 0a 7f"
    )
    assert decode_submit_key(frame_127) == (1, key_127)

    key_128 = bytes(128)
    frame_128 = encode_submit_key(key_128)
    assert frame_128[:16].hex(" ") == (
        "0d 01 00 00 00 2a 00 32 00 92 08 83 01 0a 80 01"
    )
    assert decode_submit_key(frame_128) == (1, key_128)

    key_300 = bytes(300)
    frame_300 = encode_submit_key(key_300)
    assert frame_300[:16].hex(" ") == (
        "0d 01 00 00 00 2a 00 32 00 92 08 af 02 0a ac 02"
    )
    assert decode_submit_key(frame_300) == (1, key_300)


@pytest.mark.parametrize("length", [1, 2, 15, 16, 31, 32, 126, 127, 128, 129, 255, 300])
def test_synthetic_lengths_round_trip_through_nested_protobuf(length: int) -> None:
    key = synthetic_key(length)
    frame = encode_submit_key(key, handle=0x12345678)
    assert decode_submit_key(frame) == (0x12345678, key)
    expected_varints = {1: "01", 16: "10", 127: "7f", 128: "8001", 255: "ff01", 300: "ac02"}
    if length in expected_varints:
        assert encode_varint(length).hex() == expected_varints[length]


@pytest.mark.parametrize("length", [1, 16, 31, 127, 128, 255, 300])
def test_legacy_hex_and_breville_base64_decode_to_identical_key(length: int) -> None:
    key = synthetic_key(length)
    legacy_export = key.hex()
    breville_export = base64.b64encode(key).decode("ascii")

    legacy_decoded = bytes.fromhex(legacy_export)
    breville_decoded = base64.b64decode(breville_export, validate=True)
    assert legacy_decoded == key
    assert breville_decoded == key
    assert legacy_decoded == breville_decoded
    assert encode_submit_key(legacy_decoded) == encode_submit_key(breville_decoded)


def test_export_reset_migration_and_radio_claims_are_bounded(
    spec: dict, submit_key: dict
) -> None:
    owner_export = submit_key["owner_export"]
    legacy = owner_export["legacy_chefsteps"]
    breville = owner_export["breville_plus"]
    assert "hex(K)" in legacy["encoding"]
    assert "sign-out" in legacy["sign_out_risk"]
    assert "unverified" in legacy["backup_asymmetry"]
    assert "base64(K)" in breville["encoding"]
    assert "allowBackup=false" in breville["backup_asymmetry"]
    assert "unverified" in owner_export["migration_acceptance"]
    assert "link-layer encryption" in owner_export["secrecy_and_handling"]

    assert spec["device"]["pairing"]["bonding"] == "unknown"
    reset_effect = spec["device"]["setup"]["factory_reset"]["effect"]
    assert "invalidating the previous setup" in reset_effect
    assert "unknown" in reset_effect
    assert "every stored secret key stops working" not in reset_effect


def test_stop_first_and_high_temperature_safety_are_unchanged(spec: dict) -> None:
    request_commands = spec["services"][0]["characteristics"][0]["commands"]
    assert "stop_cooking" in request_commands
    assert request_commands["start_cook_above_85c"]["advanced"] is True
    assert "button" in request_commands["start_cook_above_85c"]["advanced_reason"]
    assert "request_button_press" in request_commands

    assert spec["entities"][0]["name"] == "Stop Cooking"
    assert spec["entities"][0]["commands"]["press"] == "stop_cooking"
    assert "Stop-cooking" in spec["device"]["safety_advisory"]["summary"]
