# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Independent synthetic-vector checks for the bounded Galaxy Ring spec.

The protocol transcriptions below use only the Python standard library. They
import no SamsungOpenRing code and no repository client/helper implementation;
pytest and PyYAML are used only to load the document and run assertions.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "samsung-galaxy-ring.yaml"
DATA_SERVICE = "00001b1b-0000-1000-8000-00805f9b34fb"
WRITE_UUID = "63e30bad-4206-4596-839f-e47cbf7a4b5d"
NOTIFY_UUID = "797ae4e9-2e58-4fe8-b48d-b5c79599fb9b"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def details(spec: dict) -> dict:
    return spec["protocol_details"]


def frame(hex_text: str) -> bytes:
    return bytes.fromhex(hex_text)


def parse_sap_header(octet: int) -> dict:
    """Transcribe protocol_details.sap.header."""
    if not 0 <= octet <= 0xFF:
        raise ValueError("SAP header is not an octet")
    return {
        "variable_length": bool(octet & 0x80),
        "response": bool(octet & 0x40),
        "message_id": octet & 0x3F,
    }


def encode_sap_frame(channel: int, sap: bytes) -> bytes:
    """Transcribe protocol_details.sap.envelope."""
    if not 0 <= channel <= 0xFF:
        raise ValueError("channel is not an octet")
    if not sap:
        raise ValueError("missing SAP header")
    return bytes((channel, channel)) + sap


def decode_sap_frame(value: bytes) -> dict:
    if len(value) < 3:
        raise ValueError("truncated channel envelope or SAP header")
    if value[0] != value[1]:
        raise ValueError("mismatched channel envelope")
    header = parse_sap_header(value[2])
    return {
        "channel": value[0],
        **header,
        "header": value[2],
        "body": value[3:],
    }


def select_data_endpoints(service_uuid: str, characteristics: list[dict]) -> dict:
    """Transcribe protocol_details.gatt_role_selection.algorithm."""
    in_service = [c for c in characteristics if c["service_uuid"] == service_uuid]
    if not in_service:
        raise ValueError("Data Service not found")
    writes = [c for c in in_service if c["properties"] & 0x04]
    notifications = [c for c in in_service if c["properties"] & 0x12 == 0x12]
    if len(writes) != 1 or len(notifications) != 1:
        raise ValueError("expected one write and one Read+Notify candidate")
    selected = {"write": writes[0], "notify": notifications[0]}
    if selected["write"]["uuid"] != WRITE_UUID or selected["notify"]["uuid"] != NOTIFY_UUID:
        raise ValueError("unexpected Data characteristic UUIDs")
    return selected


def build_gesture_command(channel: int, message_id: int) -> bytes:
    return encode_sap_frame(channel, bytes((message_id,)))


def parse_gesture_event(value: bytes, channel: int = 22) -> dict:
    """Strict transcription of protocol_details.gesture_channel.event."""
    if len(value) != 7:
        raise ValueError("gesture event must be exactly seven octets")
    decoded = decode_sap_frame(value)
    if decoded["channel"] != channel:
        raise ValueError("not the gesture channel")
    if decoded["header"] != 0x02 or decoded["response"] or decoded["variable_length"]:
        raise ValueError("not a fixed gesture-event header")
    return {"counter": int.from_bytes(decoded["body"], "little")}


def parse_gesture_acknowledgement(value: bytes, channel: int = 22) -> dict:
    if len(value) != 5:
        raise ValueError("gesture acknowledgement must be five octets")
    decoded = decode_sap_frame(value)
    if decoded["channel"] != channel:
        raise ValueError("not the gesture channel")
    if decoded["header"] not in (0x40, 0x41) or not decoded["response"]:
        raise ValueError("not a gesture enable/disable response")
    message_id = decoded["message_id"]
    if decoded["variable_length"] or decoded["body"][0] != message_id:
        raise ValueError("acknowledgement parameter does not match message ID")
    return {
        "operation": "enable" if message_id == 0 else "disable",
        "success": decoded["body"][1] == 1,
    }


def build_battery_request(channel: int = 11) -> bytes:
    return encode_sap_frame(channel, b"\x03")


def parse_battery_report(value: bytes, channel: int = 11) -> dict:
    """Transcribe protocol_details.battery_channel.report.parse_rule."""
    if len(value) < 5:
        raise ValueError("truncated battery report")
    if (len(value) - 3) % 2:
        raise ValueError("truncated battery parameter pair")
    decoded = decode_sap_frame(value)
    if decoded["channel"] != channel:
        raise ValueError("not the battery channel")
    if decoded["header"] not in (0x02, 0x42):
        raise ValueError("not an accepted battery-report header")

    body = decoded["body"]
    parameters: dict[int, int] = {}
    for offset in range(0, len(body), 2):
        parameter_id, parameter_value = body[offset : offset + 2]
        if parameter_id in parameters:
            raise ValueError("duplicate battery parameter")
        parameters[parameter_id] = parameter_value
    if 5 not in parameters:
        raise ValueError("missing ring battery percentage")
    if not 0 <= parameters[5] <= 100:
        raise ValueError("invalid ring battery percentage")

    def boolean(parameter_id: int) -> bool | None:
        if parameter_id not in parameters:
            return None
        raw = parameters[parameter_id]
        if raw not in (0, 1):
            raise ValueError("invalid charging boolean")
        return bool(raw)

    def cradle_percentage() -> int | None:
        raw = parameters.get(7, 0xFF)
        if raw == 0xFF:
            return None
        if raw > 100:
            raise ValueError("invalid cradle battery percentage")
        return raw

    cradle_charging_raw = parameters.get(8, 0xFF)
    if cradle_charging_raw == 0xFF:
        cradle_charging = None
    elif cradle_charging_raw in (0, 1):
        cradle_charging = bool(cradle_charging_raw)
    else:
        raise ValueError("invalid cradle charging boolean")

    return {
        "ring_battery_percent": parameters[5],
        "ring_charging": boolean(6),
        "cradle_battery_percent": cradle_percentage(),
        "cradle_charging": cradle_charging,
        "parameters": parameters,
    }


def parse_heart_rate(value: bytes) -> dict:
    """Transcribe protocol_details.standard_heart_rate without external code."""
    if len(value) < 2:
        raise ValueError("truncated heart-rate flags or value")
    flags = value[0]
    if flags & 0xE0:
        raise ValueError("nonzero reserved heart-rate flags")

    offset = 1
    width = 2 if flags & 0x01 else 1
    if len(value) < offset + width:
        raise ValueError("truncated heart-rate value")
    heart_rate = int.from_bytes(value[offset : offset + width], "little")
    offset += width

    contact_supported = bool(flags & 0x04)
    contact_detected = bool(flags & 0x02) if contact_supported else None

    energy = None
    if flags & 0x08:
        if len(value) < offset + 2:
            raise ValueError("truncated Energy Expended")
        energy = int.from_bytes(value[offset : offset + 2], "little")
        offset += 2

    rr_intervals: list[float] = []
    zero_padding_octets = 0
    if flags & 0x10:
        remaining = value[offset:]
        if len(remaining) < 2 or len(remaining) % 2:
            raise ValueError("truncated RR interval")
        rr_intervals = [
            int.from_bytes(remaining[index : index + 2], "little") / 1024
            for index in range(0, len(remaining), 2)
        ]
    else:
        padding = value[offset:]
        if any(padding):
            raise ValueError("nonzero unparsed heart-rate octets")
        zero_padding_octets = len(padding)

    return {
        "heart_rate_bpm": heart_rate,
        "contact_supported": contact_supported,
        "contact_detected": contact_detected,
        "energy_expended_kj": energy,
        "rr_intervals_s": rr_intervals,
        "zero_padding_octets": zero_padding_octets,
    }


def test_sap_header_bits_and_doubled_channel_envelope():
    encoded = encode_sap_frame(22, b"\x00")
    assert encoded == b"\x16\x16\x00"
    decoded = decode_sap_frame(encoded)
    assert decoded == {
        "channel": 22,
        "variable_length": False,
        "response": False,
        "message_id": 0,
        "header": 0,
        "body": b"",
    }
    assert parse_sap_header(0x40) == {
        "variable_length": False,
        "response": True,
        "message_id": 0,
    }
    assert parse_sap_header(0xC2) == {
        "variable_length": True,
        "response": True,
        "message_id": 2,
    }


@pytest.mark.parametrize("value", [b"", b"\x16", b"\x16\x16"])
def test_sap_rejects_truncated_envelope_and_header(value: bytes):
    with pytest.raises(ValueError, match="truncated"):
        decode_sap_frame(value)


def test_sap_rejects_mismatched_channel_envelope():
    with pytest.raises(ValueError, match="mismatched"):
        decode_sap_frame(b"\x16\x15\x00")


def test_gesture_enable_disable_frames_match_spec(details: dict):
    gesture = details["gesture_channel"]
    channel = gesture["channel_id"]
    assert channel == 22
    for operation, message_id in (("enable", 0), ("disable", 1)):
        command = gesture["commands"][operation]
        assert command["msg_id"] == message_id
        assert build_gesture_command(channel, message_id) == frame(command["frame_hex"])


def test_gesture_event_counter_vectors(details: dict):
    event = details["gesture_channel"]["event"]
    for key in ("small_counter_vector", "synthetic_vector"):
        vector = event[key]
        assert parse_gesture_event(frame(vector["frame_hex"])) == vector["expected"]
    assert event["synthetic_vector"]["expected"]["counter"] == 0x04030201
    assert event["synthetic_vector"]["expected"]["counter"] == 67305985


def test_gesture_counter_is_one_little_endian_uint32():
    event = parse_gesture_event(bytes.fromhex("16 16 02 01 02 03 04"))
    assert event["counter"] == int.from_bytes(b"\x01\x02\x03\x04", "little")
    assert event["counter"] != int.from_bytes(b"\x01\x02\x03\x04", "big")
    assert parse_gesture_event(bytes.fromhex("16 16 02 2a 00 00 00")) == {"counter": 42}
    assert parse_gesture_event(bytes.fromhex("16 16 02 ff ff ff ff")) == {"counter": 0xFFFFFFFF}


@pytest.mark.parametrize("length", range(7))
def test_gesture_event_rejects_every_truncation(length: int):
    value = bytes.fromhex("16 16 02 01 02 03 04")
    with pytest.raises(ValueError, match="seven octets"):
        parse_gesture_event(value[:length])


@pytest.mark.parametrize(
    ("value", "error"),
    [
        (bytes.fromhex("16 16 02 01 02 03 04 00"), "seven octets"),
        (bytes.fromhex("15 15 02 01 02 03 04"), "gesture channel"),
        (bytes.fromhex("16 15 02 01 02 03 04"), "mismatched"),
        (bytes.fromhex("16 16 42 01 02 03 04"), "event header"),
        (bytes.fromhex("16 16 82 01 02 03 04"), "event header"),
        (bytes.fromhex("16 16 01 01 02 03 04"), "event header"),
    ],
)
def test_gesture_event_rejects_malformed_frames(value: bytes, error: str):
    with pytest.raises(ValueError, match=error):
        parse_gesture_event(value)


def test_gesture_acknowledgements_and_external_disable():
    enable = parse_gesture_acknowledgement(bytes.fromhex("16 16 40 00 01"))
    disable = parse_gesture_acknowledgement(bytes.fromhex("16 16 41 01 01"))
    assert enable == {"operation": "enable", "success": True}
    assert disable == {"operation": "disable", "success": True}
    # A dedicated session handler, not the codec, compares this operation with
    # its own request state and stops rather than re-enabling on external disable.
    requested_operation = "enable"
    assert disable["operation"] != requested_operation


@pytest.mark.parametrize(
    "value",
    [
        bytes.fromhex("16 16 40 00"),
        bytes.fromhex("16 16 00 00 01"),
        bytes.fromhex("16 16 41 00 01"),
        bytes.fromhex("15 15 40 00 01"),
    ],
)
def test_gesture_acknowledgement_rejects_malformed_frames(value: bytes):
    with pytest.raises(ValueError):
        parse_gesture_acknowledgement(value)


def _gatt_characteristics() -> list[dict]:
    return [
        {
            "service_uuid": "00001b1a-0000-1000-8000-00805f9b34fb",
            "uuid": WRITE_UUID,
            "properties": 0x04,
            "name": "same UUID on excluded firmware service",
        },
        {
            "service_uuid": DATA_SERVICE,
            "uuid": WRITE_UUID,
            "properties": 0x04,
            "name": "historically labelled RX",
        },
        {
            "service_uuid": DATA_SERVICE,
            "uuid": NOTIFY_UUID,
            "properties": 0x12,
            "name": "historically labelled TX",
        },
        {
            "service_uuid": DATA_SERVICE,
            "uuid": "00002a37-0000-1000-8000-00805f9b34fb",
            "properties": 0x10,
            "name": "notify-only characteristic is not the Read+Notify endpoint",
        },
    ]


def test_gatt_roles_are_selected_by_properties_inside_data_service(details: dict):
    selected = select_data_endpoints(DATA_SERVICE, _gatt_characteristics())
    expected = details["gatt_role_selection"]["expected"]
    assert selected["write"]["uuid"] == expected["write_without_response"] == WRITE_UUID
    assert selected["notify"]["uuid"] == expected["read_notify"] == NOTIFY_UUID
    assert selected["write"]["properties"] == 0x04
    assert selected["notify"]["properties"] == 0x12


@pytest.mark.parametrize(
    ("service_uuid", "error"),
    [
        ("00001b1a-0000-1000-8000-00805f9b34fb", "one write and one Read\\+Notify"),
        ("0000180d-0000-1000-8000-00805f9b34fb", "Data Service not found"),
    ],
)
def test_gatt_selection_rejects_wrong_service(service_uuid: str, error: str):
    with pytest.raises(ValueError, match=error):
        select_data_endpoints(service_uuid, _gatt_characteristics())


@pytest.mark.parametrize("index", [1, 2])
def test_gatt_selection_rejects_missing_or_duplicate_candidates(index: int):
    characteristics = _gatt_characteristics()
    characteristics.append(dict(characteristics[index]))
    with pytest.raises(ValueError, match="expected one"):
        select_data_endpoints(DATA_SERVICE, characteristics)


def test_gatt_property_swap_fails_expected_uuid_verification():
    characteristics = _gatt_characteristics()
    characteristics[1]["properties"], characteristics[2]["properties"] = (
        characteristics[2]["properties"],
        characteristics[1]["properties"],
    )
    with pytest.raises(ValueError, match="unexpected Data characteristic UUIDs"):
        select_data_endpoints(DATA_SERVICE, characteristics)


def test_battery_request_forms_and_synthetic_report(details: dict):
    battery = details["battery_channel"]
    assert battery["channel_id"] == 11
    forms = battery["request_forms"]
    openring = forms["openring_second_client_sync"]
    assert build_battery_request() == frame(openring["frame_hex"]) == bytes.fromhex("0b 0b 03")
    stock_sync = forms["stock_sync"]
    assert encode_sap_frame(11, bytes.fromhex("03 20 01")) == bytes.fromhex("0b 0b 03 20 01")
    assert stock_sync["parameter_id"] == 0x20
    assert stock_sync["second_client_validation"] == "not_established"
    stock_info = forms["stock_battery_info"]
    assert encode_sap_frame(11, b"\x02") == frame(stock_info["frame_hex"]) == bytes.fromhex("0b 0b 02")
    assert stock_info["second_client_validation"] == "not_established"

    vector = battery["report"]["synthetic_vector"]
    parsed = parse_battery_report(frame(vector["frame_hex"]))
    expected = dict(vector["expected"])
    expected["parameters"] = {6: 0, 5: 57, 7: 255, 8: 255}
    assert parsed == expected


def test_battery_report_accepts_request_and_response_header_forms():
    for header in (0x02, 0x42):
        parsed = parse_battery_report(bytes((0x0B, 0x0B, header, 5, 57)))
        assert parsed["ring_battery_percent"] == 57
        assert parsed["ring_charging"] is None


def test_battery_unknown_pairs_are_preserved_not_interpreted():
    parsed = parse_battery_report(bytes.fromhex("0b 0b 42 63 aa 05 39"))
    assert parsed["parameters"][0x63] == 0xAA
    assert parsed["ring_battery_percent"] == 57


@pytest.mark.parametrize(
    ("value", "error"),
    [
        (bytes.fromhex("0b 0b 42"), "truncated battery report"),
        (bytes.fromhex("0b 0b 42 05"), "truncated battery report"),
        (bytes.fromhex("0b 0b 42 05 39 06"), "truncated battery parameter pair"),
        (bytes.fromhex("0a 0a 42 05 39"), "battery channel"),
        (bytes.fromhex("0b 0a 42 05 39"), "mismatched"),
        (bytes.fromhex("0b 0b 03 05 39"), "accepted battery-report header"),
        (bytes.fromhex("0b 0b 82 05 39"), "accepted battery-report header"),
        (bytes.fromhex("0b 0b 42 06 00"), "missing ring battery"),
        (bytes.fromhex("0b 0b 42 05 65"), "invalid ring battery"),
        (bytes.fromhex("0b 0b 42 05 39 05 38"), "duplicate battery parameter"),
        (bytes.fromhex("0b 0b 42 05 39 06 02"), "invalid charging boolean"),
        (bytes.fromhex("0b 0b 42 05 39 07 65"), "invalid cradle battery"),
        (bytes.fromhex("0b 0b 42 05 39 08 02"), "invalid cradle charging"),
    ],
)
def test_battery_report_rejects_malformed_frames(value: bytes, error: str):
    with pytest.raises(ValueError, match=error):
        parse_battery_report(value)


@pytest.mark.parametrize("index", [0, 1])
def test_heart_rate_spec_synthetic_vectors(details: dict, index: int):
    vectors = details["standard_heart_rate"]["synthetic_vectors"]
    vector = vectors[index]
    assert parse_heart_rate(frame(vector["frame_hex"])) == vector["expected"]


def test_heart_rate_plain_uint8_has_no_hidden_contact_or_padding():
    assert parse_heart_rate(bytes.fromhex("00 46")) == {
        "heart_rate_bpm": 70,
        "contact_supported": False,
        "contact_detected": None,
        "energy_expended_kj": None,
        "rr_intervals_s": [],
        "zero_padding_octets": 0,
    }


@pytest.mark.parametrize(
    ("value", "error"),
    [
        (b"", "truncated"),
        (bytes.fromhex("06"), "truncated"),
        (bytes.fromhex("01 04"), "truncated heart-rate value"),
        (bytes.fromhex("0b 04 01 34"), "truncated Energy Expended"),
        (bytes.fromhex("10 46"), "truncated RR interval"),
        (bytes.fromhex("10 46 00"), "truncated RR interval"),
        (bytes.fromhex("20 46"), "reserved heart-rate flags"),
        (bytes.fromhex("06 48 00 01"), "nonzero unparsed"),
        (bytes.fromhex("06 48 01 00 00 00"), "nonzero unparsed"),
    ],
)
def test_heart_rate_rejects_truncation_reserved_flags_and_bad_padding(value: bytes, error: str):
    with pytest.raises(ValueError, match=error):
        parse_heart_rate(value)


def test_scope_is_model_bounded_identify_only_and_has_no_generic_controls(spec: dict, details: dict):
    device = spec["device"]
    assert device["model"] == "SM-Q509"
    assert device["integration"] == "identify_only"
    assert device["testing"] == {
        "status": "untested",
        "notes": device["testing"]["notes"],
    }
    assert details["evidence_scope"]["validated_firmware"] == "Q50XWWU2AZA4"
    assert "static/offline-only" in details["evidence_scope"]["boundary"]
    assert "protocol-verification.log" in details["evidence_scope"]["boundary"]
    compatibility = details["family_compatibility"]
    assert compatibility["protocol_validated"]["model"] == "SM-Q509"
    assert {row["model"] for row in compatibility["source_reported_only"]} == {
        "SM-Q500",
        "SM-Q508",
        "SM-Q509",
    }
    assert "entities" not in spec
    assert "commands" not in spec
    assert {service["uuid"] for service in spec["services"]} == {
        DATA_SERVICE,
        "00001b1a-0000-1000-8000-00805f9b34fb",
        "0000180d-0000-1000-8000-00805f9b34fb",
    }
    for service in spec["services"]:
        for characteristic in service["characteristics"]:
            assert "commands" not in characteristic


def test_declarative_vendor_fota_has_no_executable_update_flow(spec: dict, details: dict):
    assert len(spec["features"]) == 1
    feature = spec["features"][0]
    assert feature["type"] == "firmware_update"
    dfu = feature["dfu"]
    assert dfu["mechanisms"] == ["vendor_ble"]
    assert dfu["transport"] == "ble"
    assert dfu["services"] == ["00001b1a-0000-1000-8000-00805f9b34fb"]
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["image"]["algorithm"] == "unknown"
    assert dfu["enter"] == {
        "how": "unknown",
        "notes": dfu["enter"]["notes"],
    }
    assert "unknown" in dfu["dfu_mode"]["notes"]
    assert dfu["recovery"]["interrupted"] == "unknown"
    assert dfu["verification"] == "reported"

    transport = details["fota_transport"]
    large_data = transport["large_data"]
    assert transport["channel_id"] == 21
    assert transport["executable_commands"] is False
    assert transport["second_client_validation"] == "not_established"
    assert large_data["inner_header_length"] == 6
    assert large_data["channel_envelope_length"] == 2
    mtu = large_data["mtu_498"]
    assert mtu["aligned_payload"] - mtu["overhead_octets"] == 484
    assert mtu["body_budget_octets"] == 484
    assert "NET CRC" in transport["sequence"][0]
    assert "AP declaration" in transport["sequence"][1]
    assert transport["net_crc"]["coverage"].startswith("Header-selected NET region")
    assert "offset 512" in transport["net_crc"]["selection"]


def test_sap_scope_has_handshake_exception_and_schema_driven_parameters(details: dict):
    sap = details["sap"]
    assert "ordinary channel-11/22" in sap["envelope"]["rule"]
    assert "source-<1" in sap["envelope"]["handshake_exception"]
    assert "no channel envelope" in sap["envelope"]["handshake_exception"]
    assert "schema-driven" in sap["header"]["parameters"]
    assert "not" in sap["header"]["parameters"]
    assert "wire type tags" in sap["header"]["parameters"]


def test_bounded_session_policy_preserves_upstream_cap_and_trigger_exception(details: dict):
    policy = details["session_policy"]
    cap = policy["upstream_absolute_cap"]
    assert policy["bounded_sessions_required"] is True
    assert policy["unattended_locate"] is False
    assert cap["default_ms"] == 8 * 60 * 60 * 1000
    assert cap["default_hours"] == 8
    assert cap["persisted_across_reconnects_and_process_restarts"] is True
    assert cap["armed_at_service_window_creation_before_connect"] is True
    assert "measured_from_first_enable" not in cap
    assert cap["extended_by_gestures_repeated_activations_or_reconnects"] is False
    assert "renews" in cap["active_trigger_exception"]
    assert "not a promise" in cap["active_trigger_exception"]
    assert "finite absolute" in policy["consumer_requirement"]


def test_manual_link_is_model_specific_and_no_private_address_is_retained(spec: dict):
    manuals = [row for row in spec["helpful_urls"] if row.get("kind") == "manual"]
    assert len(manuals) == 1
    assert "SM-Q509" in manuals[0]["title"]
    assert "SM-Q509" in manuals[0]["description"]
    assert manuals[0]["url"].startswith("https://www.samsung.com/")
    text = SPEC_PATH.read_text(encoding="utf-8")
    assert not re.search(r"(?i)\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b", text)
    assert "synthetic" in text.lower()
