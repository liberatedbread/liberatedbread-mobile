# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Independent offline checks for the bounded AirPods Pro 3 AAP specification.

The packet builders and parsers below use only the Python standard library and
import no repository or upstream implementation code. YAML and pytest are used
only to load the document and report assertions. YAML Pro 3 vectors are upstream
capture-attributed CAPod test vectors, not captures made or independently
reviewed by this project. Malformed inputs are synthetic and contain no identity,
address, serial, per-device UUID, firmware identity, or key material.
"""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "apple-airpods-pro-3-aap.yaml"

COMPONENTS = {1: "single", 2: "right", 4: "left", 8: "case"}
CHARGING_STATES = {
    0: "undefined/transient",
    1: "charging",
    2: "not charging",
    4: "disconnected",
    5: "optimized charging",
}
PLACEMENTS = {0: "in-ear", 1: "out-of-ear", 2: "in-case"}
LISTENING_MODES = {1: "off", 2: "active_noise_cancellation", 3: "transparency", 4: "adaptive"}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def vectors(spec: dict) -> dict:
    return spec["protocol_details"]["test_vectors"]


def raw(vector: dict) -> bytes:
    return bytes.fromhex(vector["hex"])


def build_connect() -> bytes:
    """Transcribed from protocol_details.packet_grammar.connect."""
    return struct.pack("<HHHHQ", 0, 4, 1, 2, 0)


def build_message(opcode: int, payload: bytes = b"") -> bytes:
    """Transcribed from payload_formats.AapPacket."""
    return struct.pack("<HHH", 4, 4, opcode) + payload


def build_listening_mode(mode: int) -> bytes:
    """Transcribed from commands.set_listening_mode."""
    if mode not in LISTENING_MODES:
        raise ValueError("invalid listening mode")
    return build_message(9, bytes((0x0D, mode, 0, 0, 0)))


def parse_packet(data: bytes) -> dict:
    """Transcribed from payload_formats.AapPacket; input is one complete SDU."""
    if len(data) < 4:
        raise ValueError("short AAP header")
    packet_type, service = struct.unpack_from("<HH", data)
    if service != 4:
        raise ValueError("wrong AAP service")
    result = {"type": packet_type, "service": service, "raw": data}
    if packet_type == 0:
        if len(data) != 16:
            raise ValueError("Connect must be exactly 16 bytes")
        result["major"], result["minor"], result["features"] = struct.unpack_from("<HHQ", data, 4)
    elif packet_type == 1:
        if len(data) != 18:
            raise ValueError("Connect Response must be exactly 18 bytes")
        result["status"], result["major"], result["minor"], result["features"] = (
            struct.unpack_from("<HHHQ", data, 4)
        )
    elif packet_type == 4:
        if len(data) < 6:
            raise ValueError("short AAP Message")
        result["opcode"] = struct.unpack_from("<H", data, 4)[0]
        result["payload"] = data[6:]
    else:
        raise ValueError("packet type outside the bounded specification")
    return result


def parse_connect_response(data: bytes) -> dict:
    packet = parse_packet(data)
    if packet["type"] != 1:
        raise ValueError("not a Connect Response")
    if packet["status"] != 0:
        raise ValueError("unsuccessful Connect Response")
    return packet


def parse_battery(data: bytes) -> dict:
    """Transcribed from payload_formats.AapBattery and its enum tables."""
    packet = parse_packet(data)
    if packet["type"] != 4 or packet["opcode"] != 4:
        raise ValueError("not battery information")
    payload = packet["payload"]
    if not payload:
        raise ValueError("missing battery count")
    count = payload[0]
    if len(payload) != 1 + 5 * count:
        raise ValueError("battery count/length mismatch")
    result = {}
    for index in range(count):
        offset = 1 + 5 * index
        component, reserved_1, percent, charging, reserved_2 = payload[offset : offset + 5]
        if percent > 100:
            continue
        component_name = COMPONENTS.get(component, f"unknown_{component:02x}")
        result[component_name] = {
            "percent": percent,
            "charging": CHARGING_STATES.get(charging, "unknown"),
            "reserved": (reserved_1, reserved_2),
        }
    return result


def parse_ear_detection(data: bytes) -> tuple[str, str]:
    """Transcribed from payload_formats.AapEarDetection."""
    packet = parse_packet(data)
    if packet["type"] != 4 or packet["opcode"] != 6:
        raise ValueError("not ear detection")
    payload = packet["payload"]
    if len(payload) != 2:
        raise ValueError("ear detection must contain exactly two placements")
    return tuple(PLACEMENTS.get(value, "unknown") for value in payload)


def parse_single_control(data: bytes) -> tuple[int, int]:
    """Transcribed from payload_formats.AapListeningModeControl's common shape."""
    packet = parse_packet(data)
    if packet["type"] != 4 or packet["opcode"] != 9:
        raise ValueError("not a control Message")
    payload = packet["payload"]
    if len(payload) != 5 or payload[2:] != b"\x00\x00\x00":
        raise ValueError("not an exact padded single-value control")
    return payload[0], payload[1]


def parse_listening_mode(data: bytes) -> int:
    control_id, mode = parse_single_control(data)
    if control_id != 0x0D or mode not in LISTENING_MODES:
        raise ValueError("not a bounded listening-mode report")
    return mode


def require_listening_echo(data: bytes, requested_mode: int) -> int:
    """A valid report for another mode is not acknowledgement of this write."""
    echoed_mode = parse_listening_mode(data)
    if echoed_mode != requested_mode:
        raise ValueError("listening-mode echo does not match request")
    return echoed_mode


def test_scope_transport_and_identify_only_boundaries(spec: dict):
    device = spec["device"]
    assert device["protocol"] == "bluetooth_classic"
    assert device["transport"] == "l2cap"
    assert device["integration"] == "identify_only"
    assert "none" in device["discovery"]
    assert "methods" not in device["discovery"]
    assert "entities" not in spec
    assert device["testing"]["status"] == "untested"
    scope = spec["protocol_details"]["scope"]
    assert scope["earbud_models"] == ["A3063", "A3064", "A3065"]
    assert scope["case_models"] == ["A3122"]
    assert scope["autodetection"] is False
    assert scope["manual_model_selection_required"] is True

    profile = spec["bluetooth_classic"]["profiles"][0]
    assert profile["psm"] == 0x1001
    assert profile["secure"] is False
    assert spec["bluetooth_classic"]["serial"]["profile_psm"] == 0x1001
    assert "framing" not in spec["bluetooth_classic"]["serial"]

    verdicts = {entry["stack"]: entry for entry in device["host_compatibility"]}
    assert verdicts["android"]["status"] == "compatible"
    assert verdicts["android"]["verification"] == "reported"
    assert verdicts["corebluetooth"]["status"] == "incompatible"
    assert verdicts["corebluetooth"]["cause"] == {"missing_api": "l2cap"}

    assert set(spec["commands"]) == {
        "aap_connect",
        "aap_notification_filter_primary",
        "aap_notification_filter_all",
        "aap_init_ext_d7",
        "set_listening_mode",
    }
    assert spec["protocol_details"]["consumer_limitations"]["generic_writes"] is False


def test_current_session_order_and_validity_gate(spec: dict):
    steps = spec["initialization"]
    assert [step.get("command") for step in steps[:-1]] == [
        "aap_connect",
        "aap_notification_filter_primary",
        "aap_notification_filter_all",
        "aap_init_ext_d7",
    ]
    assert steps[0]["expect_response"] is True
    assert all(step["expect_response"] is False for step in steps[1:-1])
    assert "valid" in steps[-1]["description"]
    assert "set_listening_mode" in steps[-1]["description"]
    assert spec["commands"]["aap_connect"]["response"]["length"] == 18
    assert spec["commands"]["set_listening_mode"]["response"]["length"] == 11
    assert "valid" in spec["commands"]["set_listening_mode"]["notes"]


def test_connect_request_exact_vector(spec: dict, vectors: dict):
    expected = raw(vectors["connect_request"])
    assert len(expected) == 16
    assert build_connect() == expected
    assert bytes(spec["commands"]["aap_connect"]["value"]) == expected
    packet = parse_packet(expected)
    assert packet == {
        "type": 0,
        "service": 4,
        "raw": expected,
        "major": 1,
        "minor": 2,
        "features": 0,
    }


def test_successful_connect_response_exact_vector(vectors: dict):
    data = raw(vectors["connect_response_pro3"])
    assert len(data) == 18
    packet = parse_connect_response(data)
    assert packet["type"] == 1
    assert packet["service"] == 4
    assert packet["status"] == 0
    assert (packet["major"], packet["minor"], packet["features"]) == (1, 3, 0)


@pytest.mark.parametrize("size", [0, 1, 3, 4, 5, 15, 17, 19])
def test_malformed_fixed_packets_rejected(size: int, vectors: dict):
    if size <= 5:
        data = bytes(size)
    else:
        data = raw(vectors["connect_response_pro3"])[:size]
        if size > 18:
            data = raw(vectors["connect_response_pro3"]) + b"\x00"
    with pytest.raises(ValueError):
        parse_packet(data)


def test_nonzero_connect_status_and_wrong_service_rejected(vectors: dict):
    nonzero = bytearray(raw(vectors["connect_response_pro3"]))
    nonzero[4] = 1
    with pytest.raises(ValueError, match="unsuccessful"):
        parse_connect_response(bytes(nonzero))
    wrong_service = bytearray(raw(vectors["connect_response_pro3"]))
    wrong_service[2:4] = (22).to_bytes(2, "little")
    with pytest.raises(ValueError, match="service"):
        parse_packet(bytes(wrong_service))


def test_service_is_not_frame_length(vectors: dict):
    battery = raw(vectors["battery_pro3"])
    service = int.from_bytes(battery[2:4], "little")
    assert (service, len(battery), 4 + service) == (4, 22, 8)
    assert 4 + service != len(battery)
    assert len(parse_battery(battery)) == 3


def test_battery_exact_upstream_vector(vectors: dict):
    decoded = parse_battery(raw(vectors["battery_pro3"]))
    expected = vectors["battery_pro3"]["expected"]
    assert set(decoded) == {"left", "right", "case"}
    for component in decoded:
        assert decoded[component]["percent"] == expected[component]["percent"]
        assert decoded[component]["charging"] == expected[component]["charging"]
        assert list(decoded[component]["reserved"]) == expected[component]["reserved"]


def test_empty_battery_count_is_exact_and_valid():
    assert parse_battery(build_message(4, b"\x00")) == {}


@pytest.mark.parametrize(
    "mutation",
    [
        "missing_count",
        "truncated_entry",
        "trailing_byte",
        "understated_count",
        "overstated_count",
        "concatenated_sdu",
    ],
)
def test_malformed_battery_rejected(mutation: str, vectors: dict):
    data = raw(vectors["battery_pro3"])
    if mutation == "missing_count":
        data = data[:6]
    elif mutation == "truncated_entry":
        data = data[:-1]
    elif mutation == "trailing_byte":
        data += b"\x00"
    elif mutation == "understated_count":
        data = bytearray(data)
        data[6] = 2
        data = bytes(data)
    elif mutation == "overstated_count":
        data = bytearray(data)
        data[6] = 4
        data = bytes(data)
    else:
        data += raw(vectors["battery_pro3"])
    with pytest.raises(ValueError):
        parse_battery(data)


@pytest.mark.parametrize("invalid_percent", [101, 127, 255])
def test_invalid_battery_percent_is_omitted_not_clamped(
    invalid_percent: int, vectors: dict
):
    data = bytearray(raw(vectors["battery_pro3"]))
    data[9] = invalid_percent
    decoded = parse_battery(bytes(data))
    assert "left" not in decoded
    assert decoded["right"]["percent"] == 79
    assert decoded["case"]["percent"] == 48
    assert all(entry["percent"] <= 100 for entry in decoded.values())


# Separate Linux observations from the CAPod vectors in the YAML.
def test_case_and_left_survive_invalid_right_level_while_charging():
    data = bytes.fromhex("04 00 04 00 04 00 03 04 01 64 01 01 02 01 FF 01 01 08 01 64 01 01")
    charged = {"percent": 100, "charging": "charging", "reserved": (1, 1)}
    assert parse_battery(data) == {"left": charged, "case": charged}


@pytest.mark.parametrize(
    ("frame", "primary"),
    [("04 00 04 00 06 00 02 03", "in-case"), ("04 00 04 00 06 00 01 03", "out-of-ear")],
)
def test_unknown_secondary_preserves_primary(frame: str, primary: str):
    assert parse_ear_detection(bytes.fromhex(frame)) == (primary, "unknown")


def test_ear_detection_exact_upstream_vectors(vectors: dict):
    for name in ("ear_pro3_one_in_ear_one_case", "ear_pro3_removed_from_case"):
        assert parse_ear_detection(raw(vectors[name])) == tuple(vectors[name]["expected"])


@pytest.mark.parametrize("payload", [b"", b"\x00", b"\x00\x02\x00", b"\x00\x02\x00\x02"])
def test_malformed_ear_detection_rejected(payload: bytes):
    with pytest.raises(ValueError):
        parse_ear_detection(build_message(6, payload))


def test_ear_detection_rejects_concatenated_sdus(vectors: dict):
    data = raw(vectors["ear_pro3_one_in_ear_one_case"])
    with pytest.raises(ValueError):
        parse_ear_detection(data + data)


def test_all_listening_modes_round_trip(spec: dict, vectors: dict):
    expected_values = vectors["listening_mode_values"]
    assert expected_values == {name: value for value, name in LISTENING_MODES.items()}
    template = spec["commands"]["set_listening_mode"]["template"]
    assert template[:7] == [4, 0, 4, 0, 9, 0, 0x0D]
    assert template[7] == "{mode}"
    assert template[8:] == [0, 0, 0]
    for mode_name, value in expected_values.items():
        frame = build_listening_mode(value)
        assert parse_single_control(frame) == (0x0D, value)
        assert parse_listening_mode(frame) == value
        assert LISTENING_MODES[require_listening_echo(frame, value)] == mode_name
        other_mode = 1 if value != 1 else 2
        with pytest.raises(ValueError, match="does not match"):
            require_listening_echo(build_listening_mode(other_mode), value)


def test_transparency_exact_upstream_vector(vectors: dict):
    expected = raw(vectors["listening_mode_transparency_pro3"])
    assert build_listening_mode(3) == expected
    assert require_listening_echo(expected, 3) == 3


@pytest.mark.parametrize("mode", [0, 5, 255])
def test_invalid_listening_mode_rejected(mode: int):
    with pytest.raises(ValueError):
        build_listening_mode(mode)
    with pytest.raises(ValueError):
        parse_listening_mode(build_message(9, bytes((0x0D, mode, 0, 0, 0))))


@pytest.mark.parametrize(
    "payload",
    [
        b"\x0d\x02",
        b"\x0d\x02\x00\x00",
        b"\x0d\x02\x00\x00\x01",
        b"\x0d\x02\x00\x00\x00\x00",
        b"\x0e\x02\x00\x00\x00",
    ],
)
def test_malformed_control_shape_rejected(payload: bytes):
    with pytest.raises(ValueError):
        parse_listening_mode(build_message(9, payload))


def test_current_notification_and_init_frames_exact(spec: dict, vectors: dict):
    command_names = {
        "notification_filter_primary": "aap_notification_filter_primary",
        "notification_filter_all": "aap_notification_filter_all",
        "init_ext_d7": "aap_init_ext_d7",
    }
    for vector_name, command_name in command_names.items():
        expected = raw(vectors[vector_name])
        assert bytes(spec["commands"][command_name]["value"]) == expected
        packet = parse_packet(expected)
        assert packet["type"] == 4
        assert packet["service"] == 4
        if vector_name.startswith("notification"):
            assert packet["opcode"] == 0x000F
            assert len(packet["payload"]) == 4
        else:
            assert packet["opcode"] == 0x004D
            assert packet["payload"] == b"\xd7" + bytes(7)
        assert spec["commands"][command_name]["response"]["expected"] is False


def test_physical_procedures_are_current_apple_and_unverified(spec: dict):
    device = spec["device"]
    setup_method = device["setup"]["methods"][0]
    assert setup_method["verified"] is False
    assert "Apple" in setup_method["basis"]
    pairing = device["pairing"]["enter_pairing_mode"]["procedures"][0]
    assert pairing["verified"] is False
    assert "Apple" in pairing["basis"]
    pairing_text = " ".join(step["action"] for step in pairing["steps"])
    assert "Double-tap the front" in pairing_text
    assert "flashes white" in pairing_text

    reset = device["setup"]["factory_reset"]["procedures"][0]
    assert reset["verified"] is False
    assert "Apple" in reset["basis"]
    assert "hold_seconds" not in reset
    reset_text = " ".join(step["action"] for step in reset["steps"])
    assert reset_text.lower().count("double-tap") == 3
    assert "30 seconds" in reset_text
    assert "amber" in reset["indicator"]
    assert "white" in reset["indicator"]


def test_vector_provenance_and_deferred_surface(vectors: dict, spec: dict):
    assert vectors["evidence_label"] == "upstream_capture_attributed"
    assert "not" in vectors["boundary"]
    assert "raw Pro 3 captures" in vectors["boundary"]
    deferred = "\n".join(spec["protocol_details"]["deferred"])
    for required in (
        "BLE Proximity Pairing",
        "Heart-rate",
        "0x2E",
        "0x3B",
        "Case information",
        "Firmware",
        "key distribution",
        "Identity-message",
    ):
        assert required in deferred


def test_firmware_stays_undeclared_and_the_a3122_run_is_not_generalised(spec: dict):
    unknowns = [u for u in spec["remaining_unknowns"] if u.startswith("Firmware:")]
    assert len(unknowns) == 1
    assert "A3122" in unknowns[0] and "not generalised" in unknowns[0]
    names = " ".join(spec.get("commands", {})).lower()
    assert "firmware" not in names and "uarp" not in names
    doc = (Path(__file__).resolve().parents[1] / "docs/devices/apple-airpods-pro-3-aap.md").read_text()
    assert "- firmware metadata/update/recovery" in doc
    # The observed run began with a temporary A3064 hold offer to the primary.
    relay = doc[doc.index("## Observed A3122 firmware relay"):]
    assert relay.index("A3064 earbud image") < relay.index("offer the A3122")
