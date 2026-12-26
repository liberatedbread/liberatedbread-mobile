"""Independent stdlib codec checks for the synthetic FB201 spec vectors.

The request/response layouts and CRC below are transcribed from
``device-specs/devices/fitbit-aria-fb201.yaml``. No project implementation,
community decoder, packet capture, credential or real health record is used.
"""

from __future__ import annotations

import hmac
import struct
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/fitbit-aria-fb201.yaml").read_text(encoding="utf-8")
)
VECTORS = SPEC["protocol_details"]["test_vectors"]


class EnvelopeError(ValueError):
    """Malformed, unsupported or unauthenticated protocol-v3 envelope."""


def raw_hex(value: str) -> bytes:
    return bytes.fromhex(value)


def crc16_xmodem(data: bytes) -> int:
    """CRC-16/XMODEM: poly 0x1021, init/reflection/final XOR all zero."""
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            else:
                crc = (crc << 1) & 0xFFFF
    return crc


MEASUREMENT_FIELDS = (
    "id2",
    "impedance_raw",
    "weight",
    "timestamp",
    "user_id",
    "fat1_raw",
    "covariance_raw",
    "fat2_raw",
)


def encode_request(fields: dict, measurements: list[dict]) -> bytes:
    count = fields["measurement_count"]
    if count != len(measurements):
        raise EnvelopeError("measurement_count does not match record count")
    mac = raw_hex(fields["mac_address_hex"])
    auth_code = raw_hex(fields["auth_code_hex"])
    if len(mac) != 6 or len(auth_code) != 16:
        raise EnvelopeError("MAC and auth_code must be 6 and 16 bytes")
    body = struct.pack(
        "<II6s16sIIII",
        fields["protocol_version"],
        fields["battery_percent"],
        mac,
        auth_code,
        fields["firmware_version"],
        fields["unknown_34"],
        fields["device_clock"],
        count,
    )
    for measurement in measurements:
        body += struct.pack("<8I", *(measurement[name] for name in MEASUREMENT_FIELDS))
    if len(body) != 46 + 32 * count:
        raise EnvelopeError("request header/record length mismatch")
    return body + struct.pack("<H", crc16_xmodem(body))


def decode_request(packet: bytes) -> tuple[dict, list[dict]]:
    if len(packet) < 48:
        raise EnvelopeError("request is shorter than the 48-byte empty envelope")
    count = struct.unpack_from("<I", packet, 42)[0]
    if len(packet) != 48 + 32 * count:
        raise EnvelopeError("request length and measurement_count disagree")
    expected_crc = struct.pack("<H", crc16_xmodem(packet[:-2]))
    if not hmac.compare_digest(packet[-2:], expected_crc):
        raise EnvelopeError("request XMODEM CRC mismatch")
    (
        protocol_version,
        battery_percent,
        mac,
        auth_code,
        firmware_version,
        unknown_34,
        device_clock,
        decoded_count,
    ) = struct.unpack_from("<II6s16sIIII", packet)
    if protocol_version != 3:
        raise EnvelopeError("only protocol v3 is documented")
    fields = {
        "protocol_version": protocol_version,
        "battery_percent": battery_percent,
        "mac_address_hex": " ".join(f"{byte:02x}" for byte in mac),
        "auth_code_hex": " ".join(f"{byte:02x}" for byte in auth_code),
        "firmware_version": firmware_version,
        "unknown_34": unknown_34,
        "device_clock": device_clock,
        "measurement_count": decoded_count,
    }
    measurements = []
    for offset in range(46, 46 + 32 * count, 32):
        values = struct.unpack_from("<8I", packet, offset)
        measurements.append(dict(zip(MEASUREMENT_FIELDS, values, strict=True)))
    return fields, measurements


USER_FIELDS = (
    "min_weight_tolerance",
    "max_weight_tolerance",
    "age",
    "height",
    "weight1",
    "body_fat",
    "covariance_raw",
    "weight2",
    "timestamp",
    "trailing",
)


def encode_user(user: dict) -> bytes:
    name = user["name"].encode("ascii")
    if len(name) > 20:
        raise EnvelopeError("user name exceeds its 20-byte field")
    return struct.pack(
        "<I16s20sIII",
        user["user_id"],
        bytes(16),
        name.ljust(20, b" "),
        user["min_weight_tolerance"],
        user["max_weight_tolerance"],
        user["age"],
    ) + struct.pack("<B", user["gender_code"]) + struct.pack(
        "<7I", *(user[name] for name in USER_FIELDS[3:])
    )


def decode_user(record: bytes) -> dict:
    if len(record) != 81:
        raise EnvelopeError("user record must be exactly 81 bytes")
    user_id, padding, name, minimum, maximum, age = struct.unpack_from("<I16s20sIII", record)
    if padding != bytes(16):
        raise EnvelopeError("user padding must be zero in the captured profile")
    gender_code = record[52]
    numeric = struct.unpack_from("<7I", record, 53)
    user = {
        "user_id": user_id,
        "name": name.decode("ascii").rstrip(" "),
        "min_weight_tolerance": minimum,
        "max_weight_tolerance": maximum,
        "age": age,
        "gender_code": gender_code,
    }
    user.update(zip(USER_FIELDS[3:], numeric, strict=True))
    return user


def encode_response(fields: dict, users: list[dict]) -> bytes:
    count = fields["user_count"]
    if count != len(users):
        raise EnvelopeError("user_count does not match record count")
    body = struct.pack(
        "<IBBBI",
        fields["server_time"],
        fields["units"],
        fields["status"],
        fields["flag"],
        count,
    )
    body += b"".join(encode_user(user) for user in users)
    body += bytes(8)
    if len(body) != 19 + 81 * count:
        raise EnvelopeError("response header/record length mismatch")
    return body + struct.pack("<H", crc16_xmodem(body)) + struct.pack("<H", trailer_for(count))


def trailer_for(count: int) -> int:
    """helvetic@62a3564c helvetic/views/aria_api.py:186: 0x19 + 0x4d * users."""
    return 0x19 + 0x4D * count


def decode_response(packet: bytes) -> tuple[dict, list[dict]]:
    if len(packet) < 23:
        raise EnvelopeError("response is shorter than the 23-byte zero-user envelope")
    count = struct.unpack_from("<I", packet, 7)[0]
    if len(packet) != 23 + 81 * count:
        raise EnvelopeError("response length and user_count disagree")
    if packet[-2:] != struct.pack("<H", trailer_for(count)):
        raise EnvelopeError("unsupported response trailer")
    if count == 1 and packet[-2:] != bytes.fromhex("66 00"):
        raise EnvelopeError("captured one-user trailer must be 66 00")
    reserved = packet[11 + 81 * count : 19 + 81 * count]
    if reserved != bytes(8):
        raise EnvelopeError("captured v37 profile requires eight reserved zero bytes")
    expected_crc = struct.pack("<H", crc16_xmodem(packet[:-4]))
    if not hmac.compare_digest(packet[-4:-2], expected_crc):
        raise EnvelopeError("response XMODEM CRC mismatch")
    server_time, units, status, flag, decoded_count = struct.unpack_from("<IBBBI", packet)
    fields = {
        "server_time": server_time,
        "units": units,
        "status": status,
        "flag": flag,
        "user_count": decoded_count,
    }
    users = [
        decode_user(packet[offset : offset + 81])
        for offset in range(11, 11 + 81 * count, 81)
    ]
    return fields, users


def reseal_response(packet_without_valid_crc: bytes) -> bytes:
    """Attach a valid CRC to test semantic rejection independent of corruption."""
    body = packet_without_valid_crc[:-4]
    return body + struct.pack("<H", crc16_xmodem(body)) + packet_without_valid_crc[-2:]


def test_xmodem_standard_check_value() -> None:
    check = SPEC["protocol_details"]["binary_common"]["crc"]["check_vector"]
    assert crc16_xmodem(check["input_ascii"].encode("ascii")) == int(check["expected"], 0)


@pytest.mark.parametrize("name", ["empty_upload", "reported_measurement_upload"])
def test_request_vectors_encode_and_decode(name: str) -> None:
    vector = VECTORS[name]
    expected = raw_hex(vector["body_hex"])
    encoded = encode_request(vector["fields"], vector.get("measurements", []))
    assert encoded == expected
    assert len(encoded) == 48 + 32 * vector["fields"]["measurement_count"]
    fields, measurements = decode_request(expected)
    assert fields == vector["fields"]
    assert measurements == vector.get("measurements", [])


@pytest.mark.parametrize("name", ["empty_user_response", "one_user_response"])
def test_response_vectors_encode_and_decode(name: str) -> None:
    vector = VECTORS[name]
    expected = raw_hex(vector["body_hex"])
    encoded = encode_response(vector["fields"], vector["users"])
    assert encoded == expected
    assert len(encoded) == 23 + 81 * vector["fields"]["user_count"]
    fields, users = decode_response(expected)
    assert fields == vector["fields"]
    assert users == vector["users"]


def test_response_server_time_is_not_stale_device_clock() -> None:
    response = raw_hex(VECTORS["one_user_response"]["body_hex"])
    request = raw_hex(VECTORS["empty_upload"]["body_hex"])
    fields, _ = decode_response(response)
    request_fields, _ = decode_request(request)
    assert fields["server_time"] == 1700000100
    assert fields["server_time"] > request_fields["device_clock"]


def test_two_user_structural_boundary() -> None:
    source = VECTORS["one_user_response"]
    second = dict(source["users"][0])
    second.update(user_id=424243, name="Second Example", weight2=65000)
    fields = dict(source["fields"], user_count=2)
    packet = encode_response(fields, [source["users"][0], second])
    assert len(packet) == 185
    decoded_fields, users = decode_response(packet)
    assert decoded_fields["user_count"] == 2
    assert [user["user_id"] for user in users] == [424242, 424243]
    assert users[1]["name"] == "Second Example"


@pytest.mark.parametrize("name", ["empty_upload", "reported_measurement_upload"])
def test_request_rejects_crc_tampering(name: str) -> None:
    packet = bytearray(raw_hex(VECTORS[name]["body_hex"]))
    packet[-1] ^= 1
    with pytest.raises(EnvelopeError, match="CRC"):
        decode_request(bytes(packet))


@pytest.mark.parametrize("mutation", ["short", "trailing", "extra_record", "missing_record", "version"])
def test_request_rejects_bad_lengths_counts_and_version(mutation: str) -> None:
    empty = raw_hex(VECTORS["empty_upload"]["body_hex"])
    nonzero = raw_hex(VECTORS["reported_measurement_upload"]["body_hex"])
    if mutation == "short":
        packet = empty[:-1]
    elif mutation == "trailing":
        packet = empty + b"\x00"
    elif mutation == "extra_record":
        body = empty[:-2] + nonzero[46:-2]
        packet = body + struct.pack("<H", crc16_xmodem(body))
    elif mutation == "missing_record":
        packet = empty[:42] + struct.pack("<I", 1) + empty[46:]
    else:
        body = bytearray(empty[:-2])
        body[0] = 4
        packet = bytes(body) + struct.pack("<H", crc16_xmodem(body))
    with pytest.raises(EnvelopeError):
        decode_request(packet)


@pytest.mark.parametrize("name", ["empty_user_response", "one_user_response"])
def test_response_rejects_crc_tampering(name: str) -> None:
    packet = bytearray(raw_hex(VECTORS[name]["body_hex"]))
    packet[-3] ^= 1
    with pytest.raises(EnvelopeError, match="CRC"):
        decode_response(bytes(packet))


@pytest.mark.parametrize("mutation", ["short", "trailing", "too_many_users", "too_few_users"])
def test_response_rejects_length_and_user_count_mismatches(mutation: str) -> None:
    packet = raw_hex(VECTORS["one_user_response"]["body_hex"])
    if mutation == "short":
        packet = packet[:-1]
    elif mutation == "trailing":
        packet += b"\x00"
    elif mutation == "too_many_users":
        packet = packet[:7] + struct.pack("<I", 2) + packet[11:]
    else:
        packet = packet[:7] + struct.pack("<I", 0) + packet[11:]
    with pytest.raises(EnvelopeError, match="length"):
        decode_response(packet)


def test_response_rejects_nonzero_reserved_bytes_even_with_valid_crc() -> None:
    packet = bytearray(raw_hex(VECTORS["one_user_response"]["body_hex"]))
    packet[92] = 1
    with pytest.raises(EnvelopeError, match="reserved"):
        decode_response(reseal_response(bytes(packet)))


def test_response_rejects_other_final_tail() -> None:
    packet = raw_hex(VECTORS["one_user_response"]["body_hex"])
    packet = packet[:-2] + bytes.fromhex("ac 00")
    with pytest.raises(EnvelopeError, match="trailer"):
        decode_response(packet)


def test_encoder_rejects_count_mismatches() -> None:
    request = VECTORS["empty_upload"]
    with pytest.raises(EnvelopeError, match="count"):
        encode_request(dict(request["fields"], measurement_count=1), [])
    response = VECTORS["one_user_response"]
    with pytest.raises(EnvelopeError, match="count"):
        encode_response(dict(response["fields"], user_count=0), response["users"])


def test_scope_and_direction_stay_explicit() -> None:
    device = SPEC["device"]
    assert device["integration"] == "identify_only"
    assert "FB202" in device["notes"] and "unsupported" in device["notes"]
    server = SPEC["protocol_details"]["replacement_server"]
    assert server["executable_as_device_endpoint"] is False
    assert server["host"] == "www.fitbit.com"
    assert server["port"] == 80 and server["tls"] is False
    assert SPEC["protocol_details"]["upload_request"]["measurement_record"]["verification"] == "reported"
    assert "entities" not in SPEC


def test_trailer_depends_on_user_count_and_66_is_the_one_user_value() -> None:
    assert struct.pack("<H", trailer_for(1)) == bytes.fromhex("66 00")
    assert struct.pack("<H", trailer_for(0)) == bytes.fromhex("19 00")
    assert struct.pack("<H", trailer_for(2)) == bytes.fromhex("b3 00")
    assert VECTORS["one_user_response"]["body_hex"].replace(" ", "").endswith("6600")
    empty = VECTORS["empty_user_response"]
    assert empty["normative"] is False
    assert raw_hex(empty["body_hex"])[-2:] == bytes.fromhex("19 00")
