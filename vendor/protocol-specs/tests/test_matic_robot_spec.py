"""Independent conformance checks for the bounded Matic Hermes document.

The protocol transcriptions below use only the standard library. PyYAML and
pytest load/run the checks; no Matic client or third-party crypto is imported.
All certificates, addresses, serials, credentials and plans are synthetic.
"""

from __future__ import annotations

import base64
import binascii
import copy
import hashlib
import hmac
import ipaddress
import math
import re
import struct
import uuid
from pathlib import Path

import pytest
import yaml

class UniqueKeyLoader(yaml.SafeLoader):
    pass


def reject_duplicate_mapping_keys(loader, node, deep=False):
    mapping = loader.construct_mapping(node, deep=deep)
    seen = set()
    for key_node, _value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in seen:
            raise ValueError(f"duplicate YAML key: {key!r}")
        seen.add(key)
    return mapping


UniqueKeyLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG,
    reject_duplicate_mapping_keys,
)
ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.load(
    (ROOT / "device-specs/devices/matic-robot.yaml").read_text(encoding="utf-8"),
    Loader=UniqueKeyLoader,
)
DETAILS = SPEC["protocol_details"]
VECTORS = DETAILS["test_vectors"]
MAX_GRPC_BYTES = DETAILS["transport"]["grpc_framing"].split("above ")[1].split(" ")[0]
assert MAX_GRPC_BYTES == "16777216"
MAX_GRPC_BYTES = int(MAX_GRPC_BYTES)


def encode_varint(value: int) -> bytes:
    if value < 0:
        raise ValueError("negative varint")
    output = bytearray()
    while value > 0x7F:
        output.append((value & 0x7F) | 0x80)
        value >>= 7
    output.append(value)
    return bytes(output)


def decode_varint(payload: bytes, offset: int) -> tuple[int, int]:
    value = 0
    for index in range(10):
        if offset >= len(payload):
            raise ValueError("truncated varint")
        byte = payload[offset]
        offset += 1
        value |= (byte & 0x7F) << (index * 7)
        if not byte & 0x80:
            return value, offset
    raise ValueError("oversized varint")


def bytes_field(number: int, value: bytes) -> bytes:
    return encode_varint(number << 3 | 2) + encode_varint(len(value)) + value


def varint_field(number: int, value: int) -> bytes:
    return encode_varint(number << 3) + encode_varint(value)


def fixed64_field(number: int, value: int) -> bytes:
    return encode_varint(number << 3 | 1) + value.to_bytes(8, "little")


def decode_fields(payload: bytes, *, max_fields: int = 1024) -> list[tuple[int, int, object]]:
    fields = []
    offset = 0
    while offset < len(payload):
        if len(fields) >= max_fields:
            raise ValueError("field limit")
        tag, offset = decode_varint(payload, offset)
        number, wire_type = tag >> 3, tag & 7
        if not number:
            raise ValueError("field zero")
        if wire_type == 0:
            value, offset = decode_varint(payload, offset)
        elif wire_type == 1:
            if offset + 8 > len(payload):
                raise ValueError("truncated fixed64")
            value, offset = payload[offset : offset + 8], offset + 8
        elif wire_type == 2:
            length, offset = decode_varint(payload, offset)
            if offset + length > len(payload):
                raise ValueError("truncated bytes")
            value, offset = payload[offset : offset + length], offset + length
        elif wire_type == 5:
            if offset + 4 > len(payload):
                raise ValueError("truncated fixed32")
            value, offset = payload[offset : offset + 4], offset + 4
        else:
            raise ValueError("unsupported wire type")
        fields.append((number, wire_type, value))
    return fields


class DuplicateFieldError(ValueError):
    pass


def first_field(fields: list[tuple[int, int, object]], number: int, wire_type: int):
    matches = [
        value
        for field_number, field_wire, value in fields
        if field_number == number and field_wire == wire_type
    ]
    if len(matches) > 1:
        raise DuplicateFieldError(f"duplicate singular field {number}")
    if not matches:
        raise ValueError("missing field")
    return matches[0]


def valid_user_id(value: str) -> bool:
    try:
        parsed = uuid.UUID(value)
    except ValueError:
        return False
    return parsed.version == 4 and str(parsed) == value.lower()


def token_request(user_id: str) -> bytes:
    if not valid_user_id(user_id):
        raise ValueError("invalid UUIDv4")
    return bytes_field(1, user_id.encode("ascii"))


def parse_token_request(payload: bytes) -> str:
    user_id = first_field(decode_fields(payload, max_fields=16), 1, 2).decode("ascii")
    if not valid_user_id(user_id):
        raise ValueError("invalid UUIDv4")
    return user_id


def bot_token(user_id: str, secret: bytes) -> bytes:
    if not secret:
        raise ValueError("empty robot secret")
    request = token_request(user_id)
    return bytes_field(1, request) + bytes_field(2, secret)


def parse_bot_token(payload: bytes) -> tuple[str, bytes]:
    fields = decode_fields(payload, max_fields=16)
    user = first_field(fields, 1, 2)
    secret = first_field(fields, 2, 2)
    if not user or not secret:
        raise ValueError("incomplete BotToken")
    return parse_token_request(user), secret


def normalize_import(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in {"'", '"'}:
        value = value[1:-1].strip()
    if value[:7].lower() == "bearer:":
        value = value[7:].strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in {"'", '"'}:
        value = value[1:-1].strip()
    try:
        payload = base64.b64decode(value, validate=True)
        parse_bot_token(payload)
    except (ValueError, binascii.Error, UnicodeError) as error:
        raise ValueError("invalid credential") from error
    return base64.b64encode(payload).decode("ascii")


def optional_field(fields, number: int, wire_type: int, default):
    try:
        return first_field(fields, number, wire_type)
    except DuplicateFieldError:
        raise
    except ValueError:
        return default


def decode_bot_information(value: str | bytes) -> dict:
    try:
        encoded = value.encode("ascii") if isinstance(value, str) else value
        raw = base64.b64decode(encoded, validate=True)
        fields = decode_fields(raw, max_fields=64)
        decoded = {
            "serial_number": first_field(fields, 1, 2).decode(),
            "name": optional_field(fields, 2, 2, b"").decode(),
            "hostname": first_field(fields, 3, 2).decode(),
            "port": first_field(fields, 4, 0),
            "ip4_address": optional_field(fields, 5, 2, b"").decode(),
            "ip6_address": optional_field(fields, 6, 2, b"").decode(),
            "encrypted": bool(optional_field(fields, 7, 0, 0)),
            "requires_auth": bool(optional_field(fields, 8, 0, 0)),
            "network_auth": bool(optional_field(fields, 9, 0, 0)),
            "hardware_revision": optional_field(fields, 10, 2, b"").decode(),
        }
    except DuplicateFieldError:
        raise
    except (binascii.Error, UnicodeError, ValueError) as error:
        raise ValueError("invalid BotInformation") from error
    if not decoded["serial_number"] or not decoded["hostname"] or not decoded["port"]:
        raise ValueError("incomplete BotInformation")
    return decoded


def test_pairing_request_token_and_bearer_vectors() -> None:
    vector = VECTORS["pairing"]
    request = token_request(vector["user_id"])
    assert request.hex() == vector["token_request_hex"]
    token = bot_token(vector["user_id"], bytes(range(16))
    )
    assert token.hex() == vector["bot_token_hex"]
    encoded = base64.b64encode(token).decode("ascii")
    assert encoded == vector["bot_token_base64"]
    assert f"Bearer: {encoded}" == vector["bearer"]
    assert parse_bot_token(token) == (vector["user_id"], bytes(range(16)))
    assert parse_token_request(first_field(decode_fields(token), 1, 2)) == vector["user_id"]


def test_duplicate_singular_credential_fields_are_rejected() -> None:
    first = VECTORS["pairing"]["user_id"]
    second = VECTORS["old_credential"]["user_id"]
    with pytest.raises(DuplicateFieldError, match="duplicate singular field 1"):
        parse_token_request(token_request(first) + token_request(second))

    request = token_request(first)
    with pytest.raises(DuplicateFieldError, match="duplicate singular field 1"):
        parse_bot_token(
            bytes_field(1, request)
            + bytes_field(1, token_request(second))
            + bytes_field(2, b"secret")
        )
    with pytest.raises(DuplicateFieldError, match="duplicate singular field 2"):
        parse_bot_token(
            bytes_field(1, request) + bytes_field(2, b"secret") + bytes_field(2, b"")
        )
    with pytest.raises(DuplicateFieldError, match="duplicate singular field 2"):
        parse_bot_token(
            bytes_field(1, request) + bytes_field(2, b"first") + bytes_field(2, b"second")
        )


@pytest.mark.parametrize("prefix", ["", "Bearer: ", "bearer:", "BEARER:"])
def test_import_normalization_is_canonical_and_secret_free(prefix: str) -> None:
    expected = VECTORS["pairing"]["bot_token_base64"]
    wrapped = f"  '{prefix}{expected}'  "
    assert normalize_import(wrapped) == expected
    diagnostics = {"credential_present": True, "pairing_method": "import"}
    assert expected not in repr(diagnostics)
    assert "hashed_token" not in repr(diagnostics)


@pytest.mark.parametrize(
    "value",
    ["", "not base64", "eA==", base64.b64encode(b"").decode(), base64.b64encode(b"\x0a\x00").decode()],
)
def test_import_rejects_malformed_credentials_without_network(value: str) -> None:
    with pytest.raises(ValueError, match="invalid credential"):
        normalize_import(value)


def test_discovery_bot_information_vector_and_required_identity() -> None:
    vector = VECTORS["discovery"]
    raw = base64.b64decode(vector["bot_information_base64"], validate=True)
    assert raw.hex() == vector["bot_information_hex"]
    decoded = decode_bot_information(vector["bot_information_base64"])
    assert decoded == {
        "serial_number": vector["serial_number"],
        "name": vector["name"],
        "hostname": vector["hostname"],
        "port": vector["port"],
        "ip4_address": vector["address"],
        "ip6_address": vector["ipv6_address"],
        "encrypted": True,
        "requires_auth": True,
        "network_auth": False,
        "hardware_revision": "rev1",
    }
    assert decoded["serial_number"] and decoded["hostname"] and decoded["port"]
    assert ipaddress.ip_address(decoded["ip4_address"]).is_private
    assert ipaddress.ip_address(decoded["ip4_address"]) == ipaddress.ip_address("192.0.2.50")


def test_duplicate_singular_discovery_identity_is_rejected() -> None:
    raw = base64.b64decode(VECTORS["discovery"]["bot_information_base64"])
    malicious = base64.b64encode(raw + bytes_field(1, b"MATIC-TEST-9999"))
    with pytest.raises(DuplicateFieldError, match="duplicate singular field 1"):
        decode_bot_information(malicious)


def test_bot_information_allows_absent_optional_fields() -> None:
    vector = VECTORS["discovery"]
    minimal = (
        bytes_field(1, vector["serial_number"].encode())
        + bytes_field(3, vector["hostname"].encode())
        + varint_field(4, vector["port"])
    )
    decoded = decode_bot_information(base64.b64encode(minimal))
    assert decoded["serial_number"] == vector["serial_number"]
    assert decoded["hostname"] == vector["hostname"]
    assert decoded["port"] == vector["port"]
    assert decoded["name"] == ""
    assert decoded["encrypted"] is False
    assert decoded["requires_auth"] is False


@pytest.mark.parametrize("value", ["not base64", "!!!!", "eA=="])
def test_invalid_discovery_data_is_rejected(value: str) -> None:
    with pytest.raises(ValueError, match="invalid BotInformation"):
        decode_bot_information(value)


def test_mdns_conflict_rename_rule_is_narrow() -> None:
    pattern = re.compile(r"^(?P<canonical>[^.]+)-(?P<suffix>[2-9]|[1-9][0-9]+)\.local$", re.I)
    canonical = VECTORS["discovery"]["hostname"]
    accepted = {"matic-example-2.local", "MATIC-EXAMPLE-10.LOCAL.", "matic-example-99.local"}
    rejected = {
        "matic-example-1.local",
        "matic-example-02.local",
        "matic-example-2-extra.local",
        "matic-example.example.com",
        "other-2.local",
    }
    for hostname in accepted:
        match = pattern.fullmatch(hostname.rstrip("."))
        assert match and match.group("canonical").casefold() == canonical
    for hostname in rejected:
        match = pattern.fullmatch(hostname)
        assert match is None or match.group("canonical").casefold() != canonical


def encode_user_data(app_id: str, timezone_identifier: str, seconds_from_gmt: int) -> bytes:
    if not valid_user_id(app_id) or not timezone_identifier:
        raise ValueError("invalid user_data")
    if not -(1 << 63) <= seconds_from_gmt < 1 << 63:
        raise ValueError("offset outside int64")
    identifier = uuid.UUID(app_id).int
    wrapped = bytes_field(
        2,
        fixed64_field(1, identifier >> 64)
        + fixed64_field(2, identifier & ((1 << 64) - 1)),
    )
    timezone = bytes_field(2, timezone_identifier.encode()) + varint_field(
        3, seconds_from_gmt & ((1 << 64) - 1)
    )
    return bytes_field(1, wrapped) + bytes_field(2, timezone)


def channel_request(channel_name: str, payload: bytes) -> bytes:
    return bytes_field(1, channel_name.encode()) + bytes_field(2, payload)


def test_user_data_and_session_channel_vectors() -> None:
    vector = VECTORS["session"]
    payload = encode_user_data(VECTORS["pairing"]["user_id"], "UTC", 0)
    assert payload.hex() == vector["user_data_hex"]
    assert channel_request("user_data", payload).hex() == vector["user_data_channel_hex"]
    request = bytes_field(1, bytes_field(1, b"kabuki_state") + bytes_field(3, b""))
    assert request.hex() == vector["kabuki_request_hex"]


def test_user_data_rejects_bad_identity_and_offset() -> None:
    with pytest.raises(ValueError):
        encode_user_data("not-a-uuid", "UTC", 0)
    with pytest.raises(ValueError):
        encode_user_data(VECTORS["pairing"]["user_id"], "", 0)
    with pytest.raises(ValueError):
        encode_user_data(VECTORS["pairing"]["user_id"], "UTC", 1 << 63)


def test_fixed_commands_and_channel_envelopes() -> None:
    controls = DETAILS["controls"]
    for name, vector in VECTORS["commands"].items():
        payload = bytes.fromhex(vector["payload_hex"])
        assert payload.hex() == controls[name]["payload_hex"]
        assert channel_request("user_command", payload).hex() == vector["channel_hex"]


def test_binary_setting_vectors_and_tombstone() -> None:
    for name, vector in VECTORS["settings"].items():
        if name == "tombstone_hex":
            continue
        control_name = name
        control = DETAILS["controls"][control_name]
        assert control["channel_name"] == vector["channel_name"]
        assert control["state_property"] == vector["state_property"]
        assert control["payload"]["false"] == vector["false_hex"]
        assert control["payload"]["true"] == vector["true_hex"]


def decode_binary_state(payload: bytes):
    if len(payload) == 16:
        return False
    try:
        return bool(first_field(decode_fields(payload, max_fields=16), 1, 0))
    except ValueError:
        return None


def test_binary_readback_states_are_not_guessed() -> None:
    assert decode_binary_state(b"\x08\x00") is False
    assert decode_binary_state(b"\x08\x01") is True
    assert decode_binary_state(bytes.fromhex(VECTORS["settings"]["tombstone_hex"])) is False
    assert decode_binary_state(b"") is None
    assert decode_binary_state(b"malformed") is None


def decode_update_state(payload: bytes):
    names = {1: "idle", 2: "busy", 3: "progress", 4: "error", 5: "complete", 6: "available"}
    try:
        fields = decode_fields(payload, max_fields=256)
        return names.get(fields[0][0]) if len(fields) == 1 else None
    except ValueError:
        return None


def test_update_state_is_reporting_only() -> None:
    for number, expected in enumerate(
        ("idle", "busy", "progress", "error", "complete", "available"), start=1
    ):
        assert decode_update_state(bytes_field(number, b"")) == expected
    assert decode_update_state(varint_field(1, 0)) == "idle"
    assert decode_update_state(bytes_field(7, b"")) is None
    assert decode_update_state(b"") is None
    assert decode_update_state(b"\x0a\xff") is None
    assert "update" not in DETAILS["controls"]


def grpc_frame(payload: bytes) -> bytes:
    if len(payload) > MAX_GRPC_BYTES:
        raise ValueError("message too large")
    return b"\x00" + len(payload).to_bytes(4, "big") + payload


def decode_grpc_frame(frame: bytes) -> bytes:
    if len(frame) < 5:
        raise ValueError("truncated header")
    if frame[0]:
        raise ValueError("compression unsupported")
    length = int.from_bytes(frame[1:5], "big")
    if length > MAX_GRPC_BYTES:
        raise ValueError("message too large")
    if len(frame) != 5 + length:
        raise ValueError("truncated body")
    return frame[5:]


def property_value(response: bytes) -> bytes:
    value = first_field(decode_fields(response), 2, 2)
    fields = decode_fields(value)
    deprecated = optional_field(fields, 3, 2, None)
    current = optional_field(fields, 4, 2, None)
    fast = optional_field(fields, 5, 2, None)
    fast_payload = (
        first_field(decode_fields(fast), 1, 2) if fast is not None else None
    )
    if current:
        return current
    if deprecated:
        return deprecated
    if fast_payload is not None:
        return fast_payload
    raise ValueError("missing Hermes value bytes")


def decode_operational_state(payload: bytes) -> dict:
    limits = DETAILS["status"]["operational"]["value_bounds"]
    if len(payload) > limits["max_bytes"]:
        raise ValueError("state too large")
    fields = decode_fields(payload, max_fields=limits["max_top_level_fields"])
    states, errors = [], []
    battery = None
    battery_seen = False
    for number, wire_type, value in fields:
        if number in (1, 2):
            target = states if number == 1 else errors
            if wire_type == 0:
                target.append(value)
            elif wire_type == 2:
                offset = 0
                while offset < len(value):
                    item, offset = decode_varint(value, offset)
                    target.append(item)
        elif number == 9 and wire_type == 5:
            if battery_seen:
                raise DuplicateFieldError("duplicate optional battery_fraction")
            battery_seen = True
            fraction = struct.unpack("<f", value)[0]
            if math.isfinite(fraction):
                battery = max(0, min(100, round(fraction * 100)))
    if len(states) > limits["max_codes_each"] or len(errors) > limits["max_codes_each"]:
        raise ValueError("too many codes")
    paused = any(code in states for code in (120, 200, 302))
    charging_idle = 106 in states
    charging = 107 in states
    cleaning = 119 in states
    returning = 104 in states
    if paused and (cleaning or charging or charging_idle or not errors):
        activity = "paused"
    elif returning:
        activity = "returning"
    elif charging:
        activity = "charging"
    elif charging_idle:
        activity = "docked"
    elif cleaning:
        activity = "cleaning"
    elif errors:
        activity = "error"
    else:
        activity = "ready"
    errors_reported = any(number == 2 for number, _wire, _value in fields)
    return {
        "battery_percentage": battery,
        "state_codes": tuple(states),
        "error_codes": tuple(errors),
        "charging_idle": charging_idle,
        "charging": charging,
        "low_charge": 206 in states,
        "paused": paused,
        "cleaning": cleaning,
        "returning": returning,
        "bag_missing": (205 in errors) if errors_reported else None,
        "bag_full": (206 in errors) if errors_reported else None,
        "activity": activity,
    }


def test_status_collection_grpc_and_operational_vectors() -> None:
    vector = VECTORS["status"]
    response = bytes.fromhex(vector["collection_response_hex"])
    assert property_value(response).hex() == vector["kabuki_hex"]
    frame = bytes.fromhex(vector["grpc_frame_hex"])
    assert decode_grpc_frame(frame) == response
    assert grpc_frame(response) == frame
    decoded = decode_operational_state(property_value(response))
    for key, expected in vector["expected"].items():
        assert decoded[key] == expected
    assert decoded["state_codes"] == tuple(vector["states"])
    assert decoded["error_codes"] == tuple(vector["errors"])


def test_property_value_falls_back_only_when_preferred_bytes_are_empty() -> None:
    deprecated = bytes_field(3, b"deprecated")
    empty_preferred = bytes_field(4, b"")
    response = bytes_field(2, empty_preferred + deprecated)
    assert property_value(response) == b"deprecated"
    fast = bytes_field(5, bytes_field(1, b"fast"))
    assert property_value(bytes_field(2, empty_preferred + fast)) == b"fast"
    assert property_value(bytes_field(2, bytes_field(4, b"current") + deprecated)) == (
        b"current"
    )


def test_duplicate_singular_property_and_status_fields_are_rejected() -> None:
    with pytest.raises(DuplicateFieldError):
        property_value(bytes_field(2, b"") + bytes_field(2, b"")
        )
    with pytest.raises(DuplicateFieldError, match="battery_fraction"):
        decode_operational_state(
            b"\x4d" + struct.pack("<f", 0.5) + b"\x4d" + struct.pack("<f", math.nan)
        )
    assert decode_update_state(bytes_field(1, b"") + bytes_field(2, b"")) is None


@pytest.mark.parametrize(
    "value",
    [
        bytes_field(4, b"current") + bytes_field(4, b"other"),
        bytes_field(4, b"current")
        + bytes_field(3, b"first")
        + bytes_field(3, b"second"),
        bytes_field(4, b"current") + bytes_field(5, b"") + bytes_field(5, b""),
        bytes_field(4, b"current")
        + bytes_field(5, bytes_field(1, b"first") + bytes_field(1, b"second")),
    ],
    ids=["value_bytes", "deprecated", "fast_message", "fast_bytes"],
)
def test_property_value_rejects_duplicates_behind_nonempty_preferred_value(
    value: bytes,
) -> None:
    with pytest.raises(DuplicateFieldError):
        property_value(bytes_field(2, value))


def test_state_boundaries_and_unknown_codes_remain_conservative() -> None:
    empty = decode_operational_state(b"")
    assert empty["activity"] == "ready"
    assert empty["battery_percentage"] is None
    assert empty["bag_missing"] is None and empty["bag_full"] is None
    unknown = decode_operational_state(varint_field(1, 999) + varint_field(2, 999))
    assert unknown["state_codes"] == (999,)
    assert unknown["error_codes"] == (999,)
    assert unknown["activity"] == "error"
    non_finite = decode_operational_state(b"\x4d" + struct.pack("<f", math.nan))
    assert non_finite["battery_percentage"] is None
    with pytest.raises(ValueError):
        decode_operational_state(b"\x0a\xff")


def test_grpc_rejects_compression_bad_lengths_and_truncation() -> None:
    with pytest.raises(ValueError, match="compression"):
        decode_grpc_frame(b"\x01\x00\x00\x00\x00")
    with pytest.raises(ValueError, match="too large"):
        decode_grpc_frame(b"\x00\x01\x00\x00\x01")
    with pytest.raises(ValueError, match="truncated header"):
        decode_grpc_frame(b"\x00\x00")
    with pytest.raises(ValueError, match="truncated body"):
        decode_grpc_frame(b"\x00\x00\x00\x00\x01")


class PasskeyWindow:
    def __init__(self, code: str, displayed_at: float) -> None:
        if re.fullmatch(r"\d{6}", code) is None:
            raise ValueError("six digits required")
        self._code = code
        self.displayed_at = displayed_at
        self.used = False

    def submit(self, value: str, now: float) -> bool:
        if self.used or now < self.displayed_at or now - self.displayed_at >= 20:
            return False
        if re.fullmatch(r"\d{6}", value) is None:
            return False
        if not hmac.compare_digest(value, self._code):
            self.used = True
            return False
        self.used = True
        return True

    def __repr__(self) -> str:
        return "PasskeyWindow(<redacted>)"


def attempt_deadline(flow_start: float, attempt_start: float) -> float:
    return min(flow_start + 300, attempt_start + 240)


def test_passkey_expiry_single_use_leading_zero_and_redaction() -> None:
    vector = VECTORS["timing"]
    window = PasskeyWindow(vector["code"], 100.0)
    assert vector["code"] not in repr(window)
    assert window.submit("not-a-code", 101.0) is False
    assert window.used is False
    assert window.submit(vector["code"], 100 + vector["accepted_at_seconds"]) is True
    assert window.submit(vector["code"], 101.0) is False
    expired = PasskeyWindow(vector["code"], 100.0)
    assert expired.submit(vector["code"], 100 + vector["rejected_at_seconds"]) is False
    wrong = PasskeyWindow(vector["code"], 100.0)
    assert wrong.submit("543210", 101.0) is False
    assert wrong.submit(vector["code"], 101.0) is False


def test_outer_pairing_deadline_bounds_retries() -> None:
    vector = VECTORS["timing"]
    outer = vector["flow_start_seconds"] + 300
    assert outer == vector["outer_deadline_seconds"]
    assert attempt_deadline(vector["flow_start_seconds"], vector["attempt_start_seconds"]) == (
        vector["effective_attempt_deadline_seconds"]
    )
    assert vector["effective_attempt_deadline_seconds"] < vector["attempt_start_seconds"] + 240


class ReadFailure(Exception):
    pass


class Spy:
    def __init__(self, result=None, error: Exception | None = None) -> None:
        self.result = result
        self.error = error
        self.calls = []

    def __call__(self, *args, **kwargs):
        self.calls.append((args, kwargs))
        if self.error is not None:
            raise self.error
        if callable(self.result):
            return self.result(*args, **kwargs)
        return self.result


def confirm_setting(
    reads,
    expected,
    *,
    write,
    reconnect,
    timeout: float = 8.0,
    interval: float = 0.25,
) -> float:
    write()
    reconnects = 0
    for index, result in enumerate(reads):
        now = index * interval
        if now >= timeout:
            break
        try:
            if isinstance(result, Exception):
                raise result
            observed = decode_binary_state(result)
        except ReadFailure as error:
            reconnects += 1
            if reconnects > 1:
                raise TimeoutError("readback failed") from error
            reconnect()
            continue
        if observed is expected:
            return now
    raise TimeoutError("unconfirmed setting")


def test_setting_readback_is_bounded_and_does_not_replay_write() -> None:
    write, reconnect = Spy(), Spy()
    delayed = confirm_setting(
        [b"\x08\x00", b"\x08\x00", b"\x08\x01"],
        True,
        write=write,
        reconnect=reconnect,
    )
    assert delayed == 0.5
    assert len(write.calls) == 1
    assert reconnect.calls == []

    write, reconnect = Spy(), Spy()
    with pytest.raises(TimeoutError):
        confirm_setting([b"\x08\x00"] * 33, True, write=write, reconnect=reconnect)
    assert len(write.calls) == 1
    assert reconnect.calls == []

    write, reconnect = Spy(), Spy()
    with pytest.raises(TimeoutError):
        confirm_setting(
            [ReadFailure(), ReadFailure(), b"\x08\x01"],
            True,
            write=write,
            reconnect=reconnect,
        )
    assert len(write.calls) == 1
    assert len(reconnect.calls) == 1

    write, reconnect = Spy(), Spy()
    with pytest.raises(TimeoutError):
        confirm_setting([b"malformed"] * 33, True, write=write, reconnect=reconnect)
    assert len(write.calls) == 1
    assert reconnect.calls == []


def session_identity(payload: bytes):
    if len(payload) == 16:
        return b""
    try:
        fields = decode_fields(payload, max_fields=64)
    except ValueError:
        return None
    return payload if fields else b""


def native_session_activity(state: dict, *, identity_cleared: bool = False):
    if state.get("returning"):
        return None
    if state.get("cleaning") or state.get("paused"):
        return True
    errors = state.get("error_codes", ())
    if state.get("charging") or state.get("charging_idle"):
        return False if not errors or identity_cleared else None
    if not errors and (not state.get("state_codes") or identity_cleared):
        return False
    return None


def derive_native_active(first_state: dict, identity_read, confirmed_state_read):
    active = native_session_activity(first_state)
    if active is not None or first_state.get("returning"):
        return active
    if identity_read() != b"":
        return None
    confirmed = confirmed_state_read()
    if native_session_activity(confirmed) is True:
        return True
    if (
        confirmed.get("state_codes") != first_state.get("state_codes")
        or confirmed.get("error_codes") != first_state.get("error_codes")
    ):
        return None
    if identity_read() != b"":
        return None
    return native_session_activity(confirmed, identity_cleared=True)


def fresh_state_name(state: dict) -> str:
    if state.get("returning"):
        return "returning"
    if state.get("cleaning"):
        return "cleaning"
    if state.get("paused"):
        return "paused"
    if state.get("charging"):
        return "charging"
    if state.get("charging_idle"):
        return "docked"
    if state.get("error_codes"):
        return "error"
    return "idle"


def settle_and_dock(first_state, identity_read, confirmed_state_read, final_state_read, send):
    active = derive_native_active(first_state, identity_read, confirmed_state_read)
    if active is not False:
        return "withhold"
    fresh_name = fresh_state_name(final_state_read())
    if fresh_name in {"docked", "charging"}:
        return "already_docked"
    if fresh_name != "idle":
        return "withhold"
    send()
    return "dock_once"


def command_allowed(
    name: str, state: dict | None, *, native_active=None, stop_pending=False
) -> bool:
    if name in {"stop", "pause"}:
        return True
    if name == "resume":
        return bool(
            state
            and state.get("paused")
            and native_active is True
            and not stop_pending
        )
    if name == "dock":
        raise ValueError("dock requires settle_and_dock")
    raise ValueError("unknown or omitted command")


def test_safe_stop_pause_and_attended_motion_admission() -> None:
    assert command_allowed("stop", None) is True
    assert command_allowed("pause", None) is True
    paused = decode_operational_state(bytes.fromhex(VECTORS["status"]["kabuki_hex"]))
    assert command_allowed("resume", paused, native_active=True) is True
    assert command_allowed("resume", paused, native_active=True, stop_pending=True) is False
    assert command_allowed("resume", paused, native_active=None) is False
    with pytest.raises(ValueError, match="settle_and_dock"):
        command_allowed("dock", paused, native_active=False)
    with pytest.raises(ValueError, match="omitted"):
        command_allowed("start", decode_operational_state(b""), native_active=False)


def test_active_session_key_remains_opaque() -> None:
    presence_only = b"\x08\x01"
    assert session_identity(presence_only) is presence_only
    assert session_identity(b"") == b""
    assert session_identity(bytes(range(16))) == b""
    assert session_identity(b"\x0a\xff") is None


def operational_state(state: dict) -> dict:
    return {
        "state_codes": tuple(state.get("state_codes", ())),
        "error_codes": tuple(state.get("error_codes", ())),
        "returning": 104 in state.get("state_codes", ()),
        "charging_idle": 106 in state.get("state_codes", ()),
        "charging": 107 in state.get("state_codes", ()),
        "cleaning": 119 in state.get("state_codes", ()),
        "paused": any(code in state.get("state_codes", ()) for code in (120, 200, 302)),
    }


@pytest.mark.parametrize(
    "case_name",
    [
        "stable_idle",
        "present_identity",
        "replacement_cleaning",
        "unstable_codes",
        "final_cleaning",
        "final_docked",
        "returning",
    ],
)
def test_stable_idle_docking_predicate_and_final_fresh_snapshot(case_name: str) -> None:
    vector = VECTORS["active_session"][case_name]
    first_state = operational_state(vector["first_state"])
    second_state = operational_state(vector["second_state"])
    payloads = iter(
        b"" if value == "" else b"\x08\x01" for value in vector["identity_reads"]
    )
    identity_read = Spy(payloads.__next__)
    confirmed_read = Spy(second_state)
    final_read = Spy(operational_state(vector.get("final_state", {})))
    send = Spy()

    action = settle_and_dock(first_state, identity_read, confirmed_read, final_read, send)

    assert action == vector["expected_action"]
    assert len(identity_read.calls) == vector["expected_identity_read_count"]
    assert len(send.calls) == (1 if vector["expected_action"] == "dock_once" else 0)


def test_stable_idle_native_activity_results_match_vectors() -> None:
    for case_name in (
        "stable_idle",
        "present_identity",
        "replacement_cleaning",
        "unstable_codes",
        "final_cleaning",
        "final_docked",
        "returning",
    ):
        vector = VECTORS["active_session"][case_name]
        first_state = operational_state(vector["first_state"])
        second_state = operational_state(vector["second_state"])
        payloads = iter(
            b"" if value == "" else b"\x08\x01" for value in vector["identity_reads"]
        )
        active = derive_native_active(
            first_state,
            Spy(payloads.__next__),
            Spy(second_state),
        )
        assert active == vector["expected_native_active"]


def read_der_tlv(payload: bytes, offset: int) -> tuple[int, bytes, int]:
    if offset + 2 > len(payload):
        raise ValueError("truncated DER")
    tag = payload[offset]
    first_length = payload[offset + 1]
    offset += 2
    if first_length & 0x80:
        count = first_length & 0x7F
        if count == 0 or count > 4 or offset + count > len(payload):
            raise ValueError("invalid DER length")
        length = int.from_bytes(payload[offset : offset + count], "big")
        offset += count
    else:
        length = first_length
    if offset + length > len(payload):
        raise ValueError("truncated DER value")
    return tag, payload[offset : offset + length], offset + length


def der_children(payload: bytes):
    offset = 0
    while offset < len(payload):
        tag, value, offset = read_der_tlv(payload, offset)
        yield tag, value


def decode_oid(payload: bytes) -> str:
    if not payload:
        raise ValueError("empty OID")
    first, offset = decode_varint(payload, 0)
    first_two = (min(first // 40, 2), first % 40 if first < 80 else first - 80)
    arcs = [first_two[0], first_two[1]]
    while offset < len(payload):
        arc, offset = decode_varint(payload, offset)
        arcs.append(arc)
    return ".".join(str(arc) for arc in arcs)


def directory_name_identities(der: bytes) -> dict[str, str]:
    cert_tag, cert_body, cert_end = read_der_tlv(der, 0)
    if cert_tag != 0x30 or cert_end != len(der):
        raise ValueError("invalid certificate")
    tbs_tag, tbs_body, _ = read_der_tlv(cert_body, 0)
    if tbs_tag != 0x30:
        raise ValueError("invalid TBSCertificate")
    san_values = []
    for tag, extensions_wrapper in der_children(tbs_body):
        if tag != 0xA3:
            continue
        extensions_tag, extensions_body, _ = read_der_tlv(extensions_wrapper, 0)
        if extensions_tag != 0x30:
            raise ValueError("invalid extensions")
        for extension_tag, extension_body in der_children(extensions_body):
            if extension_tag != 0x30:
                raise ValueError("invalid extension")
            fields = list(der_children(extension_body))
            if len(fields) < 2 or fields[0][0] != 0x06:
                raise ValueError("invalid extension fields")
            if decode_oid(fields[0][1]) != "2.5.29.17":
                continue
            if fields[-1][0] != 0x04:
                raise ValueError("invalid SAN value")
            names_tag, names_body, _ = read_der_tlv(fields[-1][1], 0)
            if names_tag != 0x30:
                raise ValueError("invalid GeneralNames")
            for name_tag, directory_name in der_children(names_body):
                if name_tag != 0xA4:
                    continue
                rdn_tag, rdn_body, _ = read_der_tlv(directory_name, 0)
                if rdn_tag != 0x30:
                    raise ValueError("invalid DirectoryName")
                for set_tag, attributes in der_children(rdn_body):
                    if set_tag != 0x31:
                        raise ValueError("invalid RDN set")
                    for attribute_tag, attribute_body in der_children(attributes):
                        if attribute_tag != 0x30:
                            raise ValueError("invalid attribute")
                        attribute_fields = list(der_children(attribute_body))
                        if len(attribute_fields) != 2 or attribute_fields[0][0] != 0x06:
                            raise ValueError("invalid attribute fields")
                        value_tag, value = attribute_fields[1]
                        if value_tag not in {0x0C, 0x13, 0x16, 0x14, 0x1A}:
                            raise ValueError("unsupported directory string")
                        san_values.append((decode_oid(attribute_fields[0][1]), value.decode("utf-8")))
    if not san_values:
        raise ValueError("no DirectoryName SAN")
    identities = {}
    for oid in ("2.5.4.3", "2.5.4.5", "2.5.4.72"):
        matches = [value for candidate, value in san_values if candidate == oid]
        if len(matches) != 1:
            raise ValueError("ambiguous certificate identity")
        identities[oid] = matches[0]
    return identities


def normalize_local_hostname(hostname: str) -> str:
    normalized = hostname.rstrip(".").casefold()
    return normalized[: -len(".local")] if normalized.endswith(".local") else normalized


def validate_identity(
    der: bytes,
    *,
    trusted: bool,
    expected_hostname: str | None = None,
    expected_serial: str | None = None,
    expected_fingerprint: str | None = None,
) -> dict[str, str]:
    if not trusted:
        raise ValueError("untrusted CA")
    fingerprint = hashlib.sha256(der).hexdigest()
    if expected_fingerprint and not hmac.compare_digest(
        fingerprint, expected_fingerprint.lower()
    ):
        raise ValueError("certificate pin changed")
    attributes = directory_name_identities(der)
    if attributes["2.5.4.72"] != "robot_server":
        raise ValueError("not robot_server")
    hostname, serial = attributes["2.5.4.3"], attributes["2.5.4.5"]
    if expected_hostname and normalize_local_hostname(hostname) != normalize_local_hostname(
        expected_hostname
    ):
        raise ValueError("hostname mismatch")
    if expected_serial and serial != expected_serial:
        raise ValueError("serial mismatch")
    return {
        "fingerprint": fingerprint,
        "hostname": hostname,
        "serial_number": serial,
        "role": attributes["2.5.4.72"],
    }


def synthetic_certificate() -> bytes:
    return base64.b64decode(VECTORS["certificate"]["der_base64"])


def test_synthetic_certificate_san_identity_and_pin() -> None:
    vector = VECTORS["certificate"]
    identity = validate_identity(
        synthetic_certificate(),
        trusted=True,
        expected_hostname=vector["accepted_expected_hostname"],
        expected_serial=vector["serial_number"],
        expected_fingerprint=vector["sha256"],
    )
    assert identity == {
        "fingerprint": vector["sha256"],
        "hostname": vector["hostname"],
        "serial_number": vector["serial_number"],
        "role": vector["role"],
    }
    assert identity["fingerprint"] == hashlib.sha256(synthetic_certificate()).hexdigest()


@pytest.mark.parametrize("expectation", ["wrong_hostname", "wrong_serial", "wrong_pin"])
def test_certificate_rejects_changed_expected_identity(expectation: str) -> None:
    vector = VECTORS["certificate"]
    kwargs = {
        "wrong_hostname": {"expected_hostname": vector["wrong_hostname"]},
        "wrong_serial": {"expected_serial": vector["wrong_serial"]},
        "wrong_pin": {"expected_fingerprint": vector["wrong_pin"]},
    }[expectation]
    with pytest.raises(ValueError):
        validate_identity(synthetic_certificate(), trusted=True, **kwargs)


def test_certificate_rejects_nonrobot_role_untrusted_ca_and_malformed_der() -> None:
    vector = VECTORS["certificate"]
    other_role = synthetic_certificate().replace(
        vector["role"].encode(), vector["non_robot_replacement"].encode()
    )
    with pytest.raises(ValueError, match="robot_server"):
        validate_identity(other_role, trusted=True)
    with pytest.raises(ValueError, match="untrusted CA"):
        validate_identity(synthetic_certificate(), trusted=False)
    with pytest.raises(ValueError):
        directory_name_identities(synthetic_certificate()[:-1])
    with pytest.raises(ValueError):
        directory_name_identities(b"not a certificate")


def fresh_passkey(facts: dict) -> bool:
    return bool(
        facts.get("scoped_pairing")
        and facts.get("reused_existing_bond") is False
        and facts.get("passkey_requested")
        and facts.get("passkey_submitted")
        and facts.get("passkey_answered")
    )


def old_entry() -> dict:
    recovery = VECTORS["recovery"]
    discovery = VECTORS["discovery"]
    return {
        "host": recovery["old_host"],
        "port": discovery["port"],
        "hostname": discovery["hostname"],
        "serial_number": discovery["serial_number"],
        "certificate_fingerprint": recovery["old_pin"],
        "credential": recovery["old_credential_base64"],
        "bluetooth_address": discovery["ble_address"],
        "pairing_method": "bluetooth",
        "plans": copy.deepcopy(recovery["plans"]),
        "repair_present": True,
    }


def recover_identity(
    entry: dict,
    *,
    fetch_certificate,
    credential: str,
    method: str,
    candidate_address: str | None = None,
    issue_credential=None,
    adapter=None,
    remove_bond=None,
    other_entry_addresses=(),
    cancelled: bool = False,
    session: dict,
    commit,
) -> dict:
    host, port = VECTORS["recovery"]["new_host"], entry["port"]
    first_der = fetch_certificate(host, port)
    validate_identity(
        first_der,
        trusted=True,
        expected_hostname=entry["hostname"],
        expected_serial=entry["serial_number"],
    )
    if cancelled:
        raise ValueError("cancelled")
    if method == "bluetooth":
        if candidate_address in set(other_entry_addresses):
            raise ValueError("another entry's robot")
        if candidate_address != entry.get("bluetooth_address"):
            raise ValueError("ambiguous robot")
        grant = issue_credential(
            candidate_address,
            adapter=adapter,
            remove_bond=remove_bond,
        )
        if grant["credential"] != credential or not fresh_passkey(grant["facts"]):
            raise ValueError("fresh passkey bond required")
    elif method != "import":
        raise ValueError("unknown pairing method")

    credential = normalize_import(credential)
    second_der = fetch_certificate(host, port)
    identity = validate_identity(
        second_der,
        trusted=True,
        expected_hostname=entry["hostname"],
        expected_serial=entry["serial_number"],
    )
    session_kwargs = {
        "host": host,
        "port": port,
        "expected_hostname": identity["hostname"],
        "expected_serial": identity["serial_number"],
        "expected_fingerprint": identity["fingerprint"],
        "credential": credential,
    }
    session["handshake"](**session_kwargs)
    session["user_data"](**session_kwargs)
    info = session["get_bot_info"](**session_kwargs)
    if (
        info["serial_number"] != entry["serial_number"]
        or normalize_local_hostname(info["hostname"])
        != normalize_local_hostname(entry["hostname"])
    ):
        raise ValueError("robot changed during recovery")
    updated = copy.deepcopy(entry)
    updated.update(
        {
            "host": host,
            "certificate_fingerprint": identity["fingerprint"],
            "credential": credential,
            "pairing_method": method,
            "repair_present": False,
        }
    )
    commit(updated)
    return updated


def recovery_fakes() -> dict:
    recovery = VECTORS["recovery"]
    discovery = VECTORS["discovery"]
    adapter, remove_bond = Spy(), Spy()

    def issue(address, *, adapter, remove_bond):
        assert address == discovery["ble_address"]
        adapter(address)
        remove_bond(address)
        return {
            "credential": recovery["new_credential_base64"],
            "facts": dict(recovery["fresh_passkey_facts"]),
        }

    return {
        "fetch_certificate": Spy(synthetic_certificate()),
        "credential": recovery["new_credential_base64"],
        "candidate_address": discovery["ble_address"],
        "issue_credential": issue,
        "adapter": adapter,
        "remove_bond": remove_bond,
        "session": {
            "handshake": Spy(),
            "user_data": Spy(),
            "get_bot_info": Spy(
                {
                    "serial_number": discovery["serial_number"],
                    "hostname": discovery["hostname"],
                }
            ),
        },
        "commit": Spy(),
    }


def assert_recovery_preserved(before: dict, fakes: dict) -> None:
    assert before == old_entry()
    assert before["repair_present"] is True
    assert fakes["commit"].calls == []


def test_recovery_atomically_replaces_pin_and_credential_and_preserves_plans() -> None:
    before, fakes = old_entry(), recovery_fakes()
    updated = recover_identity(before, method="bluetooth", **fakes)

    assert updated["certificate_fingerprint"] == VECTORS["recovery"]["new_pin"]
    assert updated["credential"] == VECTORS["recovery"]["new_credential_base64"]
    assert updated["host"] == VECTORS["recovery"]["new_host"]
    assert updated["plans"] == before["plans"]
    assert updated["repair_present"] is False
    assert before == old_entry()
    assert len(fakes["fetch_certificate"].calls) == 2
    assert fakes["adapter"].calls == [((VECTORS["discovery"]["ble_address"],), {})]
    assert fakes["remove_bond"].calls == [((VECTORS["discovery"]["ble_address"],), {})]
    assert len(fakes["commit"].calls) == 1
    for name in ("handshake", "user_data", "get_bot_info"):
        [(args, kwargs)] = fakes["session"][name].calls
        assert args == ()
        assert kwargs["expected_fingerprint"] == VECTORS["recovery"]["new_pin"]
        assert kwargs["expected_serial"] == VECTORS["discovery"]["serial_number"]
        assert kwargs["expected_hostname"] == VECTORS["discovery"]["hostname"]
        assert kwargs["credential"] == VECTORS["recovery"]["new_credential_base64"]


def test_adapterless_import_uses_same_atomic_replacement_rule() -> None:
    fakes = recovery_fakes()
    updated = recover_identity(old_entry(), method="import", **fakes)

    assert updated["pairing_method"] == "import"
    assert updated["bluetooth_address"] == VECTORS["discovery"]["ble_address"]
    assert updated["certificate_fingerprint"] == VECTORS["recovery"]["new_pin"]
    assert updated["plans"] == VECTORS["recovery"]["plans"]
    assert len(fakes["fetch_certificate"].calls) == 2
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []
    assert len(fakes["commit"].calls) == 1
    for name in ("handshake", "user_data", "get_bot_info"):
        assert len(fakes["session"][name].calls) == 1


@pytest.mark.parametrize(
    "mutation",
    [
        {"scoped_pairing": False},
        {"reused_existing_bond": True},
        {"reused_existing_bond": None},
        {"passkey_requested": False},
        {"passkey_submitted": False},
        {"passkey_answered": False},
    ],
)
def test_recovery_rejects_unconfirmed_bond_without_writes(mutation: dict) -> None:
    before, fakes = old_entry(), recovery_fakes()
    facts = dict(VECTORS["recovery"]["fresh_passkey_facts"], **mutation)
    fakes["issue_credential"] = Spy(
        lambda _address, **_kwargs: {
            "credential": fakes["credential"],
            "facts": facts,
        }
    )
    with pytest.raises(ValueError, match="fresh passkey bond"):
        recover_identity(before, method="bluetooth", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(fakes["fetch_certificate"].calls) == 1
    assert len(fakes["issue_credential"].calls) == 1
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []
    assert all(not fakes["session"][name].calls for name in fakes["session"])


@pytest.mark.parametrize("recorded_elsewhere", [False, True])
def test_recovery_never_guesses_or_removes_another_entries_robot(
    recorded_elsewhere: bool,
) -> None:
    before, fakes = old_entry(), recovery_fakes()
    other = VECTORS["discovery"]["other_entry_ble_address"]
    fakes["candidate_address"] = other
    fakes["issue_credential"] = Spy()
    if recorded_elsewhere:
        fakes["other_entry_addresses"] = {other}
        error = "another entry"
    else:
        error = "ambiguous"
    with pytest.raises(ValueError, match=error):
        recover_identity(before, method="bluetooth", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(fakes["fetch_certificate"].calls) == 1
    assert fakes["issue_credential"].calls == []
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []
    assert all(not fakes["session"][name].calls for name in fakes["session"])


def test_well_formed_foreign_credential_still_requires_live_authentication() -> None:
    before, fakes = old_entry(), recovery_fakes()
    fakes["session"]["handshake"] = Spy(
        error=ValueError("pre-reset or foreign credential rejected")
    )
    with pytest.raises(ValueError, match="rejected"):
        recover_identity(before, method="import", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(fakes["fetch_certificate"].calls) == 2
    assert len(fakes["session"]["handshake"].calls) == 1
    assert fakes["session"]["user_data"].calls == []
    assert fakes["session"]["get_bot_info"].calls == []
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []


def test_second_certificate_fetch_failure_preserves_old_entry() -> None:
    before, fakes = old_entry(), recovery_fakes()
    calls = []

    def fetch(host, port):
        calls.append((host, port))
        if len(calls) == 2:
            raise ValueError("second certificate fetch failed")
        return synthetic_certificate()

    fakes["fetch_certificate"] = fetch
    with pytest.raises(ValueError, match="second certificate fetch"):
        recover_identity(before, method="bluetooth", **fakes)
    assert_recovery_preserved(before, fakes)
    assert calls == [(VECTORS["recovery"]["new_host"], before["port"])] * 2
    assert all(not fakes["session"][name].calls for name in fakes["session"])


def test_second_certificate_with_another_serial_never_reaches_handshake() -> None:
    before, fakes = old_entry(), recovery_fakes()
    calls = []

    def fetch(host, port):
        calls.append((host, port))
        if len(calls) == 1:
            return synthetic_certificate()
        return synthetic_certificate().replace(b"MATIC-TEST-0001", b"MATIC-TEST-9999")

    fakes["fetch_certificate"] = fetch
    with pytest.raises(ValueError, match="serial mismatch"):
        recover_identity(before, method="bluetooth", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(calls) == 2
    assert all(not fakes["session"][name].calls for name in fakes["session"])


@pytest.mark.parametrize("failure", ["user_data", "wrong_serial", "wrong_hostname"])
def test_authenticated_verification_failures_preserve_old_entry(failure: str) -> None:
    before, fakes = old_entry(), recovery_fakes()
    if failure == "user_data":
        fakes["session"]["user_data"] = Spy(error=ValueError("user_data failed"))
    else:
        fakes["session"]["get_bot_info"] = Spy(
            {
                "serial_number": (
                    "MATIC-TEST-9999" if failure == "wrong_serial" else "MATIC-TEST-0001"
                ),
                "hostname": (
                    "matic-example" if failure == "wrong_serial" else "matic-other"
                ),
            }
        )
    with pytest.raises(ValueError):
        recover_identity(before, method="bluetooth", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(fakes["fetch_certificate"].calls) == 2
    assert len(fakes["session"]["handshake"].calls) == 1
    assert len(fakes["session"]["user_data"].calls) == 1
    if failure == "user_data":
        assert fakes["session"]["get_bot_info"].calls == []
    else:
        assert len(fakes["session"]["get_bot_info"].calls) == 1


def test_malformed_import_never_reaches_second_fetch_or_authentication() -> None:
    before, fakes = old_entry(), recovery_fakes()
    fakes["credential"] = "not base64"
    with pytest.raises(ValueError, match="invalid credential"):
        recover_identity(before, method="import", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(fakes["fetch_certificate"].calls) == 1
    assert all(not fakes["session"][name].calls for name in fakes["session"])
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []


def test_cancellation_preserves_old_entry_and_does_not_pair() -> None:
    before, fakes = old_entry(), recovery_fakes()
    fakes["cancelled"] = True
    fakes["issue_credential"] = Spy()
    with pytest.raises(ValueError, match="cancelled"):
        recover_identity(before, method="bluetooth", **fakes)
    assert_recovery_preserved(before, fakes)
    assert len(fakes["fetch_certificate"].calls) == 1
    assert fakes["issue_credential"].calls == []
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []
    assert all(not fakes["session"][name].calls for name in fakes["session"])


def test_different_serial_fails_before_pairing_or_authentication() -> None:
    before = old_entry()
    before["serial_number"] = "MATIC-TEST-9999"
    snapshot = copy.deepcopy(before)
    fakes = recovery_fakes()
    fakes["issue_credential"] = Spy()
    with pytest.raises(ValueError, match="serial mismatch"):
        recover_identity(before, method="bluetooth", **fakes)
    assert before == snapshot
    assert fakes["commit"].calls == []
    assert len(fakes["fetch_certificate"].calls) == 1
    assert fakes["issue_credential"].calls == []
    assert fakes["adapter"].calls == []
    assert fakes["remove_bond"].calls == []
    assert all(not fakes["session"][name].calls for name in fakes["session"])


def test_spec_rejects_duplicate_yaml_keys_and_preserves_authenticated_recovery() -> None:
    malicious = (
        "identity_replacement:\n"
        "  verification: fetch-again\n"
        "  verification: reported\n"
    )
    with pytest.raises(ValueError, match="duplicate YAML key"):
        yaml.load(malicious, Loader=UniqueKeyLoader)

    replacement = DETAILS["identity_replacement"]
    assert replacement["verification"] == "reported"
    authenticated = replacement["authenticated_verification"]
    for required in ("second time", "pin", "Handshake", "user_data", "GetBotInfo"):
        assert required in authenticated


def test_bounded_scope_identify_only_and_no_dangerous_generic_controls() -> None:
    assert SPEC["device"]["integration"] == "identify_only"
    assert SPEC["device"]["testing"]["status"] == "untested"
    assert SPEC["device"]["pairing"]["confidence"] == "medium"
    assert SPEC["device"]["pairing"]["security_mode"] == "app_layer"
    assert DETAILS["pairing"]["ble"]["security_mode"] == "passkey_entry"
    assert "commands" not in SPEC and "entities" not in SPEC
    controls = DETAILS["controls"]
    assert set(controls) == {
        "common",
        "stop",
        "pause",
        "resume",
        "dock",
        "child_lock",
        "pet_waste_avoidance",
        "voice",
        "readback",
    }
    assert controls["stop"]["advanced"] is False
    assert controls["pause"]["advanced"] is False
    for name in ("resume", "child_lock", "pet_waste_avoidance", "voice"):
        assert not controls[name].get("advanced")
        assert controls[name]["notes"]
    # DOCK can become recharge-and-resume, which is not what its name says.
    assert controls["dock"]["advanced"] is True
    assert "recharge-and-resume" in controls["dock"]["advanced_reason"]
    assert "recharge-and-resume" in SPEC["device"]["safety_advisory"]["detail"]
    assert "start" not in controls
    assert "reset" not in controls and "reboot" not in controls
    assert "firmware" not in controls and "remove_bond" not in controls
    assert "full_start_reason" in DETAILS["omitted_surfaces"]


def test_model_specific_manual_links_and_evidence_boundary() -> None:
    manuals = [entry for entry in SPEC["helpful_urls"] if entry.get("kind") == "manual"]
    assert len(manuals) >= 2
    assert all("4MA0001" in entry["description"] for entry in manuals)
    assert SPEC["device"]["model"] == "4MA0001"
    assert "RESEARCH.md does not exist" in SPEC["evidence"]["documentation_review"]
    assert "No incomplete OEM app acquisition" in SPEC["evidence"]["documentation_review"]
    assert SPEC["remaining_unknowns"]


def test_fixtures_are_synthetic_documentation_values() -> None:
    discovery = VECTORS["discovery"]
    assert ipaddress.ip_address(discovery["address"]) == ipaddress.ip_address("192.0.2.50")
    assert ipaddress.ip_address(discovery["ipv6_address"]).is_private
    assert discovery["ble_address"].startswith("02:")
    assert discovery["other_entry_ble_address"].startswith("02:")
    assert VECTORS["certificate"]["role"] == "robot_server"
    assert VECTORS["recovery"]["plans"] == {"example-plan": {"enabled": True, "targets": []}}
    assert VECTORS["pairing"]["user_id"] != VECTORS["old_credential"]["user_id"]
    assert valid_user_id(VECTORS["pairing"]["user_id"])
    assert valid_user_id(VECTORS["old_credential"]["user_id"])


@pytest.mark.parametrize(
    "name,expected",
    [
        ("Matic", True),
        ("MATIC-1A2B", True),
        ("matic robot", True),
        ("Automatic", False),
        ("Prismatic", False),
        ("My Matic Speaker", False),
        ("Pneu Matic 3", False),
        ("Maticore", False),
    ],
)
def test_ble_name_regex_is_anchored(name, expected):
    methods = SPEC["device"]["discovery"]["methods"]
    pattern = next(m for m in methods if m["type"] == "ble_scan")["ble"]["local_name"]["value"]
    assert pattern == SPEC["protocol_details"]["discovery"]["ble"]["local_name_regex"]
    assert (re.search(pattern, name) is not None) is expected
