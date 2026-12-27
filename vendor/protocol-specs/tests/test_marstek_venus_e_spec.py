"""Prove the Marstek Venus E spec implementable without a client library.

The frame and payload transcriptions below use only the Python standard
library and import no project protocol code. Pytest and YAML are used only to
bind those transcriptions to the published document and its vectors. No radio,
battery, network device, power output or firmware operation is contacted.
"""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "marstek-venus-e.yaml"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def xor(data: bytes) -> int:
    """protocol_details.normal_frame: XOR every supplied byte."""
    result = 0
    for byte in data:
        result ^= byte
    return result


def build_normal_frame(command: int, payload: bytes = b"") -> bytes:
    """Transcribe protocol_details.normal_frame.encoder."""
    if not 0 <= command <= 0xFF:
        raise ValueError("command is not one byte")
    if len(payload) > 250:
        raise ValueError("one-byte total length permits at most 250 payload bytes")
    body = bytes((0x73, 5 + len(payload), 0x23, command)) + payload
    return body + bytes((xor(body),))


def parse_normal_frame(data: bytes) -> tuple[int, bytes]:
    """Transcribe protocol_details.normal_frame.decoder for exactly one frame."""
    if len(data) < 5:
        raise ValueError("truncated normal frame")
    if data[0] != 0x73 or data[2] != 0x23:
        raise ValueError("not the normal 0x73/0x23 frame family")
    if data[1] < 5 or data[1] != len(data):
        raise ValueError("declared total length differs from actual length")
    if data[-1] != xor(data[:-1]):
        raise ValueError("checksum mismatch")
    return data[3], data[4:-1]


def parse_identity(payload: bytes) -> dict[str, str]:
    """Transcribe payload_formats.Identity_0x04.parse_rules."""
    if len(payload) > 250:
        raise ValueError("identity exceeds the normal payload ceiling")
    text = payload.decode("ascii", errors="strict")
    names = {
        "type": "device_type",
        "id": "device_id",
        "sn": "serial_number",
        "mac": "mac_address",
        "dev_ver": "firmware_version",
        "fc_ver": "firmware_version",
        "fw": "firmware_version",
        "hw": "hardware_version",
    }
    result: dict[str, str] = {}
    for segment in text.split(","):
        if "=" not in segment:
            continue
        key, value = segment.split("=", 1)
        key = key.strip()
        if key in names:
            result[names[key]] = value.strip()
    return result


def parse_network(payload: bytes) -> dict[str, str]:
    """Transcribe payload_formats.Network_0x24.parse_rules."""
    if len(payload) > 250:
        raise ValueError("network reply exceeds the normal payload ceiling")
    text = payload.decode("ascii", errors="strict")
    names = {
        "ip": "ip_address",
        "gate": "gateway",
        "gateway": "gateway",
        "mask": "subnet_mask",
        "dns": "dns_server",
    }
    result: dict[str, str] = {}
    for segment in text.split(","):
        if ":" not in segment:
            continue
        key, value = segment.split(":", 1)
        key = key.strip()
        if key in names:
            result[names[key]] = value.strip()
    return result


def parse_local_api(payload: bytes) -> dict[str, int | bool]:
    """Transcribe payload_formats.LocalAPI_0x28.parse_rules."""
    if not 3 <= len(payload) <= 250:
        raise ValueError("local-API status needs three through 250 bytes")
    if payload[0] not in (0, 1):
        raise ValueError("unknown local-API flag")
    return {
        "enabled": payload[0] == 1,
        "port": struct.unpack_from("<H", payload, 1)[0],
    }


_STRUCT_TYPES = {
    "uint8": "B",
    "uint16": "H",
    "int16": "h",
    "uint32": "I",
}


def decode_bms(payload: bytes, fields: list[dict]) -> dict:
    """Transcribe payload_formats.BMS_0x14 using its declared field table."""
    if not 80 <= len(payload) <= 250:
        raise ValueError("BMS payload must contain at least 80 bytes")
    result: dict[str, float | int] = {}
    for field in fields:
        if field["name"] == "cell_voltages" or field["type"] == "bytes":
            continue
        offset = field["offset"]
        length = field["length"]
        if offset + length > 80:
            raise AssertionError("documented BMS scalar exceeds the minimum layout")
        if field.get("endianness") != "little" and length > 1:
            raise AssertionError("every multibyte BMS scalar must be little-endian")
        raw = struct.unpack_from("<" + _STRUCT_TYPES[field["type"]], payload, offset)[0]
        result[field["name"]] = raw * field.get("scale", 1)

    cell = next(field for field in fields if field["name"] == "cell_voltages")
    assert (cell["offset"], cell["length"]) == (48, 32)
    result["cell_voltages"] = [
        struct.unpack_from("<H", payload, 48 + 2 * index)[0] * cell["scale"]
        for index in range(16)
    ]
    return result


def write_characteristic(spec: dict) -> dict:
    service = spec["services"][0]
    return next(
        characteristic
        for characteristic in service["characteristics"]
        if characteristic["role"] == "command"
    )


def test_exact_normal_frame_vectors(spec):
    vectors = spec["protocol_details"]["normal_frame"]["vectors"]
    assert len(vectors) == 6
    for name, vector in vectors.items():
        if "payload_ascii" in vector:
            payload = vector["payload_ascii"].encode("ascii")
        else:
            payload = bytes.fromhex(vector["payload_hex"])
        expected = bytes.fromhex(vector["frame_hex"])
        actual = build_normal_frame(vector["command"], payload)
        assert actual == expected, name
        assert actual.hex(" ") == vector["frame_hex"], name
        assert parse_normal_frame(actual) == (vector["command"], payload), name


def test_only_five_declared_reads_and_they_match_the_frame_builder(spec):
    commands = write_characteristic(spec)["commands"]
    assert set(commands) == {
        "read_runtime",
        "read_identity",
        "read_bms",
        "read_network",
        "read_local_api_status",
    }
    for name, command in commands.items():
        assert not command.get("advanced", False), name
        expected = build_normal_frame(command["command_id"])
        assert bytes(command["value"]) == expected, name
        assert len(expected) == 5, name


def test_checksum_and_length_validation_reject_malformed_frames(spec):
    vector = spec["protocol_details"]["normal_frame"]["vectors"]["identity_ascii_test"]
    valid = bytes.fromhex(vector["frame_hex"])
    mutations = []
    for index, value in (
        (-1, valid[-1] ^ 0x01),
        (1, 0x08),
        (1, 0x0A),
        (0, 0x72),
        (2, 0x22),
    ):
        candidate = bytearray(valid)
        candidate[index] = value
        mutations.append(bytes(candidate))
    mutations.extend((valid[:-1], valid + b"\x00", b"", b"\x73\x05\x23"))
    for candidate in mutations:
        with pytest.raises(ValueError):
            parse_normal_frame(candidate)


def test_identity_parser_is_length_bounded_and_uses_synthetic_values(spec):
    example = spec["payload_formats"]["Identity_0x04"]["example"].encode("ascii")
    assert parse_identity(example) == {
        "device_type": "VENUS-E",
        "firmware_version": "TEST-FW",
        "hardware_version": "V2",
        "device_id": "<site-id>",
        "serial_number": "<serial>",
        "mac_address": "00:00:5e:00:53:01",
    }
    assert parse_identity(b"type=VENUS=E,broken,fw=one,fc_ver=two") == {
        "device_type": "VENUS=E",
        "firmware_version": "two",
    }
    assert parse_identity(b"") == {}
    for invalid in (b"A" * 251, b"type=\xff"):
        with pytest.raises((ValueError, UnicodeDecodeError)):
            parse_identity(invalid)


def test_network_parser_is_length_bounded_and_accepts_gateway_aliases(spec):
    example = spec["payload_formats"]["Network_0x24"]["example"].encode("ascii")
    assert parse_network(example) == {
        "ip_address": "192.0.2.10",
        "gateway": "192.0.2.1",
        "subnet_mask": "255.255.255.0",
        "dns_server": "192.0.2.1",
    }
    assert parse_network(b"gate:192.0.2.254,broken") == {
        "gateway": "192.0.2.254"
    }
    assert parse_network(b"") == {}
    for invalid in (b"A" * 251, b"ip:\xff"):
        with pytest.raises((ValueError, UnicodeDecodeError)):
            parse_network(invalid)


def test_local_api_status_is_bounded_and_never_a_configuration_write(spec):
    payload = bytes((0x01, 0x90, 0x1F))
    frame = build_normal_frame(0x28, payload)
    command, decoded_payload = parse_normal_frame(frame)
    assert command == 0x28
    assert parse_local_api(decoded_payload) == {"enabled": True, "port": 8080}
    assert parse_local_api(b"\x00\x00\x00") == {"enabled": False, "port": 0}
    assert parse_local_api(payload + b"\xff") == {"enabled": True, "port": 8080}
    for invalid in (b"", b"\x01", b"\x01\x90", b"\x02\x90\x1f", b"\x01" * 251):
        with pytest.raises(ValueError):
            parse_local_api(invalid)


def test_synthetic_80_byte_bms_vector_and_frame(spec):
    vector = spec["protocol_details"]["synthetic_bms_vector"]
    payload = bytes.fromhex(vector["payload_hex"])
    frame = bytes.fromhex(vector["frame_hex"])
    assert len(payload) == 80
    assert len(frame) == 85
    assert frame == build_normal_frame(0x14, payload)
    assert parse_normal_frame(frame) == (0x14, payload)

    decoded = decode_bms(payload, spec["payload_formats"]["BMS_0x14"]["fields"])
    expected = vector["expected"]
    assert set(decoded) == set(expected)
    for name, expected_value in expected.items():
        if name == "cell_voltages":
            assert len(decoded[name]) == 16
            assert decoded[name] == pytest.approx(expected_value)
        else:
            assert decoded[name] == pytest.approx(expected_value), name

    with pytest.raises(ValueError):
        decode_bms(payload[:79], spec["payload_formats"]["BMS_0x14"]["fields"])
    longer = decode_bms(payload + b"\xff", spec["payload_formats"]["BMS_0x14"]["fields"])
    assert longer["cell_voltages"] == pytest.approx(expected["cell_voltages"])
    corrupted = bytearray(frame)
    corrupted[-1] ^= 1
    with pytest.raises(ValueError):
        parse_normal_frame(bytes(corrupted))


def test_bms_cells_end_at_byte_79_and_scalars_fit_minimum_layout(spec):
    fields = spec["payload_formats"]["BMS_0x14"]["fields"]
    cell = next(field for field in fields if field["name"] == "cell_voltages")
    assert cell["offset"] + cell["length"] == 80
    for field in fields:
        assert field["offset"] + field["length"] <= 80
        if field["type"] != "bytes" and field["length"] > 1:
            assert field["endianness"] == "little"


def test_runtime_dispatch_preserves_variants_and_tentative_short_offsets(spec):
    runtime = spec["protocol_details"]["runtime_0x03"]
    assert runtime["selection"]["reject_below"] == 37
    assert runtime["selection"]["rules"] == [
        {"variant": "short_tentative", "min_payload": 37, "max_payload": 59},
        {"variant": "long_base", "min_payload": 60, "max_payload": 99},
        {
            "variant": "long_extended",
            "min_payload": 100,
            "max_payload": 250,
            "inherits": "long_base",
        },
    ]
    variants = runtime["variants"]
    for rule in runtime["selection"]["rules"]:
        fields = variants[rule["variant"]]["fields"]
        for field in fields:
            assert field["offset"] + field["length"] <= rule["min_payload"]
    short = variants["short_tentative"]
    assert short["verification"] == "hypothesis"
    assert all(field["tentative"] is True for field in short["fields"])
    assert variants["long_extended"]["inherits"] == "long_base"

    every_field = [
        field
        for variant in variants.values()
        for field in variant["fields"]
    ]
    assert not any(field["offset"] in (0x6D, 0x6E) for field in every_field)
    assert not any("ble_lock" in field["name"] for field in every_field)
    assert not any("depth_of_discharge" in field["name"] for field in every_field)


def matching_variants(variants: list[dict], advertised_name: str) -> list[dict]:
    """Transcribe variants[].identification.local_name_prefix matching."""
    return [
        variant
        for variant in variants
        if advertised_name.startswith(variant["identification"]["local_name_prefix"])
    ]


def test_identify_only_scope_and_v2_v3_boundary(spec):
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["testing"]["status"] == "untested"
    assert spec["protocol_handler"] == "marstek_venus_e_versioned"
    assert spec["entities"] == []
    assert not spec.get("commands")
    variants = spec["device"]["variants"]
    assert [variant["identification"]["local_name_prefix"] for variant in variants] == [
        "MST_ACCP_",
        "MST_VNSE3_",
    ]
    assert all("advertised_name_prefix" not in variant for variant in variants)
    assert variants[0]["protocol_evidence"] == "community_hardware_tested"
    assert variants[1]["protocol_evidence"] == "candidate_only_not_proven_equivalent"
    assert len(spec["protocol_details"]["excluded_operations"]["operations"]) == 7


def test_prefix_matching_selects_one_generation_and_applies_feature_scope(spec):
    variants = spec["device"]["variants"]
    v2_model, v3_model = [variant["model"] for variant in variants]
    v2_matches = matching_variants(variants, "MST_ACCP_001122")
    v3_matches = matching_variants(variants, "MST_VNSE3_A1B2")
    assert [variant["model"] for variant in v2_matches] == [v2_model]
    assert [variant["model"] for variant in v3_matches] == [v3_model]

    assert matching_variants([variants[0]], "MST_VNSE3_A1B2") == []
    assert matching_variants([variants[1]], "MST_ACCP_001122") == []
    for unrelated in (
        "MST_ACCP",
        "MST_VNSE3",
        "MST_OTHER_001122",
        "VENUS_E_001122",
        "mst_accp_001122",
    ):
        assert matching_variants(variants, unrelated) == []

    all_models = {v2_model, v3_model}

    def applicable_feature_types(model: str) -> set[str]:
        return {
            feature["type"]
            for feature in spec.get("features", [])
            if model in feature.get("variants", all_models)
        }

    assert "firmware_update" in applicable_feature_types(v2_matches[0]["model"])
    assert "firmware_update" not in applicable_feature_types(v3_matches[0]["model"])


def test_protocol_boundaries_and_ota_unknowns_remain_explicit(spec):
    boundaries = spec["protocol_details"]["protocol_boundaries"]
    assert boundaries["alternate_legacy"]["status"] == "excluded"
    assert boundaries["ota"]["status"] == "documented_as_distinct_not_implementable"
    assert boundaries["wired_modbus"]["status"] == "separate_protocol"

    feature = next(item for item in spec["features"] if item["type"] == "firmware_update")
    assert feature["variants"] == ["Venus E 2.0 / V2 (MST-BIE5-2500)"]
    dfu = feature["dfu"]
    assert dfu["mechanisms"] == ["vendor_ble"]
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["image"]["algorithm"] == "unknown"
    assert dfu["image"]["source"] == "unknown"
    assert dfu["enter"]["how"] == "unknown"
    assert "command" not in dfu["enter"]
    assert dfu["recovery"]["interrupted"] == "unknown"


def test_model_specific_official_manual_is_declared(spec):
    manuals = [entry for entry in spec["helpful_urls"] if entry.get("kind") == "manual"]
    assert len(manuals) == 1
    manual = manuals[0]
    assert manual["url"].startswith(
        "https://cdn.shopify.com/s/files/1/0746/1575/0952/files/"
    )
    assert "Venus E 3.0" in manual["description"]
    assert "MST-BIE5-2500" in manual["description"]
    assert "verified 2026-11-29" in manual["description"]


# Divisors transcribed from the two pinned public parsers, which agree:
# jaapp/ha-marstek-ble@59ea1c3 marstek_device.py:318-329 and
# rweijnen/marstek-venus-monitor@489b8c4 RuntimeInfo.ts (energy counters).
# Monthly charge is /1000 but monthly discharge is /100 in both.
SOURCE_ENERGY_DIVISORS = {
    "daily_energy_charged": (14, 100),
    "monthly_energy_charged": (18, 1000),
    "daily_energy_discharged": (22, 100),
    "monthly_energy_discharged": (26, 100),
    "total_energy_charged": (41, 100),
    "total_energy_discharged": (45, 100),
}
_FORMATS = {("int16", 2): "<h", ("uint16", 2): "<H", ("uint32", 4): "<I", ("uint8", 1): "<B"}


def decode_runtime_fields(payload: bytes, fields: list[dict]) -> dict:
    decoded = {}
    for field in fields:
        raw = struct.unpack_from(_FORMATS[(field["type"], field["length"])], payload, field["offset"])[0]
        decoded[field["name"]] = raw * field.get("scale", 1)
    return decoded


def test_synthetic_extended_runtime_vector_exercises_scales(spec):
    extended = spec["protocol_details"]["runtime_0x03"]["variants"]["long_extended"]
    vector = extended["synthetic_vector"]
    payload = bytes.fromhex(vector["payload_hex"])
    assert len(payload) == 100
    decoded = decode_runtime_fields(payload, extended["fields"])
    for name, expected in vector["expected"].items():
        assert decoded[name] == pytest.approx(expected), name
    for name, (offset, divisor) in SOURCE_ENERGY_DIVISORS.items():
        independent = struct.unpack_from("<I", payload, offset)[0] / divisor
        assert decoded[name] == pytest.approx(independent), name
