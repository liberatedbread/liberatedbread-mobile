# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Independent offline checks for the synthetic QardioArm 2 specification.

The decoders and DFU container builder below use only the Python standard
library. They import none of the repository's implementation code and read no
vendor binary. YAML/pytest are used only to load the document and report
assertions. No value here is a real login, authorization value, device ID,
patient measurement or vendor signature.
"""

from __future__ import annotations

import hashlib
import io
import json
import re
import struct
import zipfile
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "qardio-arm-2.yaml"
OLD_SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "qardio-arm.yaml"
MEASUREMENT_UUID = "00002a35-0000-1000-8000-00805f9b34fb"
FEATURE_UUID = "00002a49-0000-1000-8000-00805f9b34fb"
CONTROL_UUID = "583cb5b3-875d-40ed-9098-c39eb0c1983d"
STATUS_UUID = "712f0003-6ce1-4447-994c-d85e078f6bf5"
BMS_SERVICE_UUID = "0000181e-0000-1000-8000-00805f9b34fb"
BMS_CONTROL_UUID = "00002aa4-0000-1000-8000-00805f9b34fb"
BMS_FEATURE_UUID = "00002aa5-0000-1000-8000-00805f9b34fb"
ENGINEERING_UUID = "107efd5d-de10-4f30-8c1f-3730687fd3ef"
SPECIAL_MANTISSAS = {0x07FF, 0x0800, 0x07FE, 0x0802, 0x0801}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text())


def characteristic(document: dict, uuid: str) -> dict:
    for service in document["services"]:
        for char in service.get("characteristics") or []:
            if char["uuid"] == uuid:
                return char
    raise AssertionError(f"{uuid} not found")


def service(document: dict, uuid: str) -> dict:
    return next(item for item in document["services"] if item["uuid"] == uuid)


def decode_sfloat(raw: int) -> float | None:
    mantissa = raw & 0x0FFF
    if mantissa in SPECIAL_MANTISSAS:
        return None
    if mantissa & 0x0800:
        mantissa -= 0x1000
    exponent = (raw >> 12) & 0x0F
    if exponent & 0x08:
        exponent -= 0x10
    return mantissa * 10.0**exponent


def encode_sfloat(value: int, exponent: int = 0) -> bytes:
    if not -0x800 <= value < 0x800 or not -8 <= exponent < 8:
        raise ValueError("not an ordinary SFLOAT test value")
    raw = (value & 0x0FFF) | ((exponent & 0x0F) << 12)
    return struct.pack("<H", raw)


def parse_measurement(record: bytes) -> dict:
    if len(record) < 7:
        raise ValueError("short fixed portion")
    flags = record[0]
    if flags & 0xE0:
        raise ValueError("reserved flag")
    result = {"kpa": bool(flags & 1)}
    for name, offset in (("systolic", 1), ("diastolic", 3), ("map", 5)):
        result[name] = decode_sfloat(int.from_bytes(record[offset : offset + 2], "little"))
    cursor = 7
    for mask, name, size in ((2, "timestamp", 7), (4, "pulse", 2), (8, "user_id", 1), (16, "status", 2)):
        if not flags & mask:
            continue
        if cursor + size > len(record):
            raise ValueError("truncated optional field")
        value = record[cursor : cursor + size]
        if name == "timestamp":
            result[name] = (int.from_bytes(value[:2], "little"), *value[2:])
        elif name == "pulse":
            result[name] = decode_sfloat(int.from_bytes(value, "little"))
        else:
            result[name] = int.from_bytes(value, "little")
        cursor += size
    if cursor != len(record):
        raise ValueError("trailing bytes")
    return result


def build_measurement() -> bytes:
    return b"\x04" + b"".join(encode_sfloat(value) for value in (120, 80, 95, 72))


def is_result(decoded: dict) -> bool:
    systolic = decoded["systolic"]
    diastolic = decoded["diastolic"]
    return systolic is not None and diastolic is not None and 0 < diastolic < systolic


def parse_a200_response(packet: bytes, expected_type: int, value_names: dict[int, str]) -> str:
    if len(packet) != 3:
        raise ValueError("A200 status responses are exactly three bytes")
    if packet[0] != 0 or packet[1] != expected_type:
        raise ValueError("wrong status prefix or response type")
    return value_names.get(packet[2], "unknown")


def encode_varint(value: int) -> bytes:
    if value < 0:
        raise ValueError("unsigned protobuf varints only")
    encoded = bytearray()
    while True:
        part = value & 0x7F
        value >>= 7
        encoded.append(part | (0x80 if value else 0))
        if not value:
            return bytes(encoded)


def decode_varint(data: bytes, offset: int) -> tuple[int, int]:
    value = 0
    for shift in range(0, 70, 7):
        if offset == len(data):
            raise ValueError("truncated varint")
        part = data[offset]
        offset += 1
        value |= (part & 0x7F) << shift
        if part < 0x80:
            return value, offset
    raise ValueError("oversized varint")


def protobuf_varint(field: int, value: int) -> bytes:
    return encode_varint(field << 3) + encode_varint(value)


def protobuf_bytes(field: int, value: bytes) -> bytes:
    return encode_varint((field << 3) | 2) + encode_varint(len(value)) + value


def protobuf_fields(data: bytes) -> list[tuple[int, int, int | bytes]]:
    fields = []
    offset = 0
    while offset < len(data):
        tag, offset = decode_varint(data, offset)
        number, wire = tag >> 3, tag & 7
        if wire == 0:
            value, offset = decode_varint(data, offset)
        elif wire == 2:
            size, offset = decode_varint(data, offset)
            if offset + size > len(data):
                raise ValueError("truncated bytes field")
            value = data[offset : offset + size]
            offset += size
        else:
            raise ValueError("unsupported wire type in synthetic packet")
        fields.append((number, wire, value))
    return fields


def field(fields: list[tuple[int, int, int | bytes]], number: int, wire: int):
    return next(value for item_number, item_wire, value in fields if (item_number, item_wire) == (number, wire))


def build_synthetic_secure_dfu(vector: dict) -> tuple[bytes, bytes, dict]:
    """Build a new Nordic-shaped packet and ZIP, never a vendor artifact."""
    application = bytes.fromhex(vector["application_hex"])
    hash_message = protobuf_varint(1, vector["hash_type"]) + protobuf_bytes(2, hashlib.sha256(application).digest()[::-1])
    init = b"".join(
        (
            protobuf_varint(1, vector["fw_version"]),
            protobuf_varint(2, vector["hardware_version"]),
            protobuf_bytes(3, encode_varint(vector["softdevice_requirement"])),
            protobuf_varint(4, vector["image_type"]),
            protobuf_varint(7, len(application)),
            protobuf_bytes(8, hash_message),
        )
    )
    command = protobuf_varint(1, 1) + protobuf_bytes(2, init)
    # Generated test filler checks only the declared slot width. It is not a
    # signature, not derived from the vendor DAT, and never printed or stored.
    signature_filler = hashlib.sha256(b"QardioArm 2 synthetic non-signature").digest() * 2
    assert len(signature_filler) == vector["signature_length_bytes"]
    signed = protobuf_bytes(1, command) + protobuf_varint(2, vector["signature_type"]) + protobuf_bytes(3, signature_filler)
    dat = protobuf_bytes(2, signed)
    manifest = {"manifest": {"application": {"bin_file": "synthetic.bin", "dat_file": "synthetic.dat"}}}
    archive_buffer = io.BytesIO()
    with zipfile.ZipFile(archive_buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("synthetic.bin", application)
        archive.writestr("synthetic.dat", dat)
        archive.writestr("manifest.json", json.dumps(manifest).encode())
    return application, dat, {"zip_bytes": archive_buffer.getvalue(), "manifest": manifest}


def test_measurement_example_is_independently_rebuilt_and_parsed(spec):
    expected = spec["payload_formats"]["BloodPressureMeasurement"]["example"]
    record = build_measurement()
    assert record == bytes.fromhex(expected)
    decoded = parse_measurement(record)
    assert decoded == {"kpa": False, "systolic": 120, "diastolic": 80, "map": 95, "pulse": 72}
    assert is_result(decoded)


def test_every_documented_measurement_vector_parses(spec):
    rules = spec["payload_formats"]["BloodPressureMeasurement"]["parse_rules"]
    worked = [rule for rule in rules if rule.startswith("Worked synthetic")]
    assert len(worked) == 2
    packets = [re.search(r"(?:\b[0-9a-f]{2}\b ?){7,}", rule).group(0).strip() for rule in worked]
    complete = parse_measurement(bytes.fromhex(packets[0]))
    assert complete["timestamp"] == (2025, 10, 11, 8, 30, 0)
    assert complete["pulse"] == 72
    assert complete["user_id"] == 255
    assert complete["status"] == 4
    assert is_result(complete)
    in_progress = parse_measurement(bytes.fromhex(packets[1]))
    assert in_progress["systolic"] is None
    assert not is_result(in_progress)


def test_sfloat_special_and_signed_values():
    for mantissa in SPECIAL_MANTISSAS:
        assert decode_sfloat(mantissa) is None
        assert decode_sfloat(mantissa | 0xF000) is None
    assert decode_sfloat(0xF0A0) == pytest.approx(16.0)
    assert decode_sfloat(0x0FFF) == -1
    assert decode_sfloat(0x1001) == 10


def test_measurement_rejects_malformed_optional_layouts():
    with pytest.raises(ValueError):
        parse_measurement(bytes.fromhex("04 78 00 50 00 5f"))
    with pytest.raises(ValueError):
        parse_measurement(bytes.fromhex("20 78 00 50 00 5f 00"))
    with pytest.raises(ValueError):
        parse_measurement(bytes.fromhex("04 78 00 50 00 5f 00 48"))
    with pytest.raises(ValueError):
        parse_measurement(bytes.fromhex("00 78 00 50 00 5f 00 48 00"))


def test_measurement_format_matches_parser(spec):
    fields = {item["name"]: item for item in characteristic(spec, MEASUREMENT_UUID)["format"]}
    assert {name: fields[name]["mask"] for name in fields if name.startswith("flags_")} == {
        "flags_unit_kpa": 1,
        "flags_timestamp_present": 2,
        "flags_pulse_present": 4,
        "flags_user_id_present": 8,
        "flags_status_present": 16,
    }
    assert [(name, fields[name]["offset"]) for name in ("systolic_sfloat", "diastolic_sfloat", "map_sfloat")] == [
        ("systolic_sfloat", 1),
        ("diastolic_sfloat", 3),
        ("map_sfloat", 5),
    ]


def test_cuff_size_examples_and_unknown_values(spec):
    names = {0: "standard", 1: "large"}
    example = spec["payload_formats"]["A200CuffSizeResponse"]["example"]
    assert parse_a200_response(bytes.fromhex(example), 3, names) == "standard"
    assert parse_a200_response(bytes.fromhex("00 03 01"), 3, names) == "large"
    assert parse_a200_response(bytes.fromhex("00 03 02"), 3, names) == "unknown"
    with pytest.raises(ValueError):
        parse_a200_response(bytes.fromhex("00 03"), 3, names)
    with pytest.raises(ValueError):
        parse_a200_response(bytes.fromhex("01 03 00"), 3, names)
    with pytest.raises(ValueError):
        parse_a200_response(bytes.fromhex("00 05 00"), 3, names)


def test_charging_examples_and_unknown_values(spec):
    names = {0: "not_charging", 1: "charging"}
    example = spec["payload_formats"]["A200ChargingStateResponse"]["example"]
    assert parse_a200_response(bytes.fromhex(example), 5, names) == "charging"
    assert parse_a200_response(bytes.fromhex("00 05 00"), 5, names) == "not_charging"
    assert parse_a200_response(bytes.fromhex("00 05 ff"), 5, names) == "unknown"
    with pytest.raises(ValueError):
        parse_a200_response(bytes.fromhex("00 05 01 00"), 5, names)


def test_status_response_table_agrees_with_payload_formats(spec):
    table = spec["protocol_details"]["status_responses"]
    assert table["length_bytes"] == 3 and table["prefix"] == 0
    assert table["response_types"][3]["payload_format"] == "A200CuffSizeResponse"
    assert table["response_types"][5]["payload_format"] == "A200ChargingStateResponse"
    assert table["response_types"][3]["request"] == [3, 1]
    assert table["response_types"][5]["request"] == [5, 1]


def test_documentary_commands_keep_inflation_advanced_and_cancel_accessible(spec):
    commands = characteristic(spec, CONTROL_UUID)["commands"]
    assert commands["start_measurement"]["value"] == [0xF1, 0x01]
    assert commands["start_measurement"]["advanced"] is True
    safety = spec["protocol_details"]["consumer_limitations"]
    assert safety["attended_inflation"] is True
    assert safety["generic_inflation_binding"] is False
    assert commands["start_measurement"]["advanced_reason"]
    assert commands["cancel_measurement"]["value"] == [0xF1, 0x02]
    assert commands["cancel_measurement"]["advanced"] is False
    assert commands["request_cuff_size"]["value"] == [0x03, 0x01]
    assert commands["request_charging_state"]["value"] == [0x05, 0x01]
    assert all(command["verification"] == "reported" for command in commands.values())


def test_corrected_gatt_roles_and_absent_invented_surfaces(spec):
    assert characteristic(spec, FEATURE_UUID)["properties"] == ["read"]
    bms = service(spec, BMS_SERVICE_UUID)
    assert {char["uuid"] for char in bms["characteristics"]} == {BMS_CONTROL_UUID, BMS_FEATURE_UUID}
    assert "control point" in characteristic(spec, BMS_CONTROL_UUID)["name"].lower()
    assert "feature" in characteristic(spec, BMS_FEATURE_UUID)["name"].lower()
    assert all("commands" not in char for char in bms["characteristics"])
    all_uuids = {
        char["uuid"]
        for item in spec["services"]
        for char in item.get("characteristics") or []
    }
    assert ENGINEERING_UUID not in all_uuids
    assert "00002a36-0000-1000-8000-00805f9b34fb" not in all_uuids
    assert "00002a52-0000-1000-8000-00805f9b34fb" not in all_uuids


def test_identify_only_session_and_secret_boundaries(spec):
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["testing"]["status"] == "untested"
    assert "entities" not in spec
    login = spec["protocol_details"]["application_login"]
    assert login["value_length_bytes"] == 4
    assert login["values_reproduced"] is False
    assert login["generic_initialization_write"] is False
    assert all("write" not in step for step in spec["initialization"])
    assert spec["device"]["pairing"]["security_mode"] == "just_works"
    assert "No I/O" in spec["device"]["pairing"]["enter_pairing_mode"]["notes"]
    assert spec["protocol_details"]["single_device_lock"]["enable_command_exposed"] is False


def test_dfu_declared_hash_link_and_policy_boundaries(spec):
    package = spec["protocol_details"]["dfu_package"]
    application = package["application"]
    init = package["init_packet"]
    assert application["size_bytes"] == 156104
    assert init["size_bytes"] == 141
    assert bytes.fromhex(application["sha256"])[::-1].hex() == init["hash"]["reversed_sha256"]
    assert init["app_size_matches"] is True
    assert init["signature"]["length_bytes"] == 64
    assert init["signature"]["cryptographic_verification"] == "not performed"
    assert "redacted" in init["signature"]["contents"]
    dfu = spec["features"][0]["dfu"]
    assert dfu["mechanisms"] == ["nordic_secure_dfu"]
    assert dfu["enter"]["how"] == "unknown"
    assert "command" not in dfu["enter"]
    assert dfu["recovery"]["interrupted"] == "unknown"
    assert set(dfu["dfu_mode"]) == {"notes"}


def test_synthetic_dfu_sha256_and_reversed_link(spec):
    vector = spec["protocol_details"]["dfu_package"]["synthetic_vector"]
    application = bytes.fromhex(vector["application_hex"])
    digest = hashlib.sha256(application).digest()
    assert digest.hex() == vector["sha256"]
    assert digest[::-1].hex() == vector["reversed_sha256"]
    assert len(application) == 32


def test_synthetic_signed_init_packet_shape_without_vendor_binary(spec):
    vector = spec["protocol_details"]["dfu_package"]["synthetic_vector"]
    application, dat, container = build_synthetic_secure_dfu(vector)
    packet = protobuf_fields(dat)
    signed = protobuf_fields(field(packet, 2, 2))
    command = protobuf_fields(field(signed, 1, 2))
    init = protobuf_fields(field(command, 2, 2))
    hash_message = protobuf_fields(field(init, 8, 2))
    assert field(command, 1, 0) == 1
    assert field(signed, 2, 0) == vector["signature_type"]
    assert len(field(signed, 3, 2)) == vector["signature_length_bytes"]
    assert field(init, 1, 0) == vector["fw_version"]
    assert field(init, 2, 0) == vector["hardware_version"]
    assert decode_varint(field(init, 3, 2), 0) == (vector["softdevice_requirement"], 2)
    assert field(init, 4, 0) == vector["image_type"]
    assert field(init, 7, 0) == len(application)
    assert field(hash_message, 1, 0) == vector["hash_type"]
    assert field(hash_message, 2, 2) == hashlib.sha256(application).digest()[::-1]
    assert container["manifest"]["manifest"]["application"] == {"bin_file": "synthetic.bin", "dat_file": "synthetic.dat"}


def test_synthetic_dfu_zip_round_trip_has_neutral_manifest(spec):
    vector = spec["protocol_details"]["dfu_package"]["synthetic_vector"]
    application, dat, container = build_synthetic_secure_dfu(vector)
    with zipfile.ZipFile(io.BytesIO(container["zip_bytes"])) as archive:
        assert archive.testzip() is None
        assert set(archive.namelist()) == {"synthetic.bin", "synthetic.dat", "manifest.json"}
        assert archive.read("synthetic.bin") == application
        assert archive.read("synthetic.dat") == dat
        manifest = json.loads(archive.read("manifest.json"))
    assert manifest == container["manifest"]
    assert "version" not in manifest["manifest"]["application"]


def test_actual_manifest_metadata_has_no_version_or_a100_scope(spec):
    package = spec["protocol_details"]["dfu_package"]
    assert package["scope"].startswith("A200 application 1.26.11 only")
    assert package["manifest"]["version_field_present"] is False
    assert package["manifest"]["application"] == {
        "bin_file": "the application image (.bin)",
        "dat_file": "the init packet (.dat)",
    }
    assert package["application"]["firmware_revision"] == "1.26.11"
    assert package["application"]["softdevice_requirement"] == 168


def test_old_spec_has_no_hypothetical_dfu_or_a200_payload():
    old = yaml.safe_load(OLD_SPEC_PATH.read_text())
    assert "A100/A101" in old["device"]["name"]
    assert old["device"]["identification"]["local_names"] == ["QardioARM", "QardioArm"]
    assert "QardioARM 2" not in old["device"]["identification"]["local_names"]
    assert not any(feature.get("type") == "firmware_update" for feature in old.get("features", []))
    old_text = OLD_SPEC_PATH.read_text()
    assert "791a0ab934b0b8ede7185bc12a4ca35fc3c6b6eb47f7bf2a6a84ff1cf22cee65" not in old_text
    firmware = old["protocol_details"]["firmware_update_evidence"]
    assert firmware["a200_zip_applies"] is False
    assert firmware["mechanism"] == "unknown"
    commands = characteristic(old, CONTROL_UUID)["commands"]
    assert commands["start_measurement"]["advanced"] is True
    assert commands["cancel_measurement"].get("advanced", False) is False


def test_arm_2_manual_link_is_model_specific(spec):
    manuals = [item for item in spec["helpful_urls"] if item["kind"] == "manual"]
    assert len(manuals) == 1
    assert "A200" in manuals[0]["description"]
    assert "Arm 2" in manuals[0]["description"]
    assert manuals[0]["url"].startswith("https://")


def test_status_characteristic_is_not_assigned_a_waveform_format(spec):
    status = characteristic(spec, STATUS_UUID)
    assert status["properties"] == ["notify"]
    assert "format" not in status
    assert "not infer ecg" in status["notes"].lower()


def test_identification_does_not_claim_every_blood_pressure_cuff(spec):
    identification = spec["device"]["identification"]
    assert identification["local_names"] == ["QardioARM 2"]
    assert "00001810-0000-1000-8000-00805f9b34fb" not in identification.get("service_uuids", [])

