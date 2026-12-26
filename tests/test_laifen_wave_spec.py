#!/usr/bin/env python3
"""Independent Laifen Wave dialect vectors and rejection checks.

Codecs below use only the standard library and import no project/client code.
YAML and pytest are used only to load the published contract and run assertions.
No hardware, personal history, per-unit identifier or firmware image is used.
"""

from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).parents[1]
ORIGINAL = yaml.safe_load((ROOT / "device-specs/devices/laifen-wave-original.yaml").read_text())
NEWER = yaml.safe_load((ROOT / "device-specs/devices/laifen-wave-tb92.yaml").read_text())
ORIGINAL_AA = ORIGINAL["protocol_details"]["original_short_aa"]
NEWER_AA = NEWER["protocol_details"]["newer_aa"]
PRO_STATUS = NEWER["protocol_details"]["community_pro_status_5a"]


def xor8(data):
    result = 0
    for byte in data:
        result ^= byte
    return result


def with_xor(data):
    return bytes(data + bytes([xor8(data)]))


def encode_original_settings(mode, strength, range_, speed):
    return with_xor(bytes([0xAA, 0x04, 0x01, 0x04, mode, strength, range_, speed]))


def encode_original_duration(seconds):
    return with_xor(bytes.fromhex("aa050102") + seconds.to_bytes(2, "big"))


def encode_newer(command, payload):
    payload = bytes(payload)
    if len(payload) > 255:
        raise ValueError("ordinary newer-AA payload exceeds one-byte length")
    return with_xor(bytes([0xAA]) + command.to_bytes(2, "big") + bytes([0, 0, len(payload)]) + payload)


def validate_original_frame(frame):
    if len(frame) < 5 or frame[0] != 0xAA:
        raise ValueError("not an original short-AA frame")
    if len(frame) != 5 + frame[3]:
        raise ValueError("original short-AA length mismatch")
    if xor8(frame) != 0:
        raise ValueError("original short-AA checksum mismatch")


def validate_newer_frame(frame):
    if len(frame) < 7 or frame[0] != 0xAA:
        raise ValueError("not a newer-AA frame")
    if frame[3:5] != b"\x00\x00":
        raise ValueError("not an ordinary newer-AA frame")
    if len(frame) != 7 + frame[5]:
        raise ValueError("newer-AA length mismatch")
    if xor8(frame) != 0:
        raise ValueError("newer-AA checksum mismatch")


def validate_pro_frame(frame):
    if len(frame) < 7 or frame[0] != 0x5A or frame[4] != 0:
        raise ValueError("not a bounded community Pro frame")
    if len(frame) != 7 + frame[5]:
        raise ValueError("community Pro length mismatch")
    if xor8(frame) != 0:
        raise ValueError("community Pro checksum mismatch")


def parse_original_status(frame):
    validate_original_frame(frame)
    contract = ORIGINAL_AA["community_status_26"]
    if len(frame) != contract["total_length"] or frame[:4] != bytes.fromhex("aa0a0215"):
        raise ValueError("not the bounded 26-byte original status")
    if frame[3] != contract["payload_length"]:
        raise ValueError("wrong original status payload length")
    mode = frame[4]
    if mode not in range(4):
        raise ValueError("invalid original mode")
    battery = frame[18]
    if battery > 100:
        raise ValueError("invalid original battery")
    slots = ORIGINAL_AA["community_status_26"]["mode_slots"]
    settings = []
    for index in range(slots["slot_count"]):
        base = slots["first_offset"] + slots["slot_length"] * index
        settings.append(list(frame[base : base + slots["slot_length"]]))
    return {"mode_index": mode, "battery_percent": battery, "mode_settings": settings}


def vector_bytes(vector):
    return bytes.fromhex(vector["frame_hex"])


ORIGINAL_VECTORS = ORIGINAL_AA["test_vectors"]
NEWER_VECTORS = NEWER_AA["test_vectors"]


@pytest.mark.parametrize("vector", ORIGINAL_VECTORS, ids=lambda row: row["name"])
def test_original_vectors_reproduce_spec(vector):
    expected = vector_bytes(vector)
    kind = vector["kind"]
    if kind == "combined_mode_settings":
        values = vector["input"]
        actual = encode_original_settings(
            values["mode_index"],
            values["vibration_strength"],
            values["oscillation_range"],
            values["oscillation_speed"],
        )
    elif kind == "duration":
        actual = encode_original_duration(vector["input"]["seconds"])
    elif kind == "fixed_frame":
        actual = expected
    else:
        raise AssertionError(f"unknown original vector kind: {kind}")
    assert actual == expected
    validate_original_frame(actual)


@pytest.mark.parametrize("vector", NEWER_VECTORS, ids=lambda row: row["name"])
def test_newer_vectors_reproduce_spec(vector):
    expected = vector_bytes(vector)
    if vector["kind"] == "duration":
        values = vector["input"]
        actual = encode_newer(
            values["command"],
            [values["mode_index"], *values["seconds"].to_bytes(2, "big")],
        )
    elif vector["kind"] == "fixed_frame":
        actual = expected
    else:
        raise AssertionError(f"unknown newer vector kind: {vector['kind']}")
    assert actual == expected
    validate_newer_frame(actual)


def test_required_original_frames_are_exact():
    vectors = {row["name"]: row["frame_hex"].replace(" ", "") for row in ORIGINAL_VECTORS}
    assert vectors["original_combined_mode_0"] == "aa04010400020505a9"
    assert vectors["original_duration_120"] == "aa0501020078d4"
    assert vectors["original_duration_300"] == "aa050102012c81"


def test_required_newer_frames_are_exact():
    vectors = {row["name"]: row["frame_hex"].replace(" ", "") for row in NEWER_VECTORS}
    assert vectors["newer_power_start"] == "aa010800000101a3"
    assert vectors["newer_power_stop"] == "aa010800000100a2"
    assert vectors["newer_duration_mode_0_120"] == "aa0200000003000078d3"


@pytest.mark.parametrize("vector", ORIGINAL_VECTORS, ids=lambda row: row["name"])
def test_original_checksum_corruption_is_rejected(vector):
    bad = bytearray(vector_bytes(vector))
    bad[-1] ^= 0x01
    with pytest.raises(ValueError, match="checksum"):
        validate_original_frame(bad)


@pytest.mark.parametrize("vector", NEWER_VECTORS, ids=lambda row: row["name"])
def test_newer_checksum_corruption_is_rejected(vector):
    bad = bytearray(vector_bytes(vector))
    bad[-1] ^= 0x01
    with pytest.raises(ValueError, match="checksum"):
        validate_newer_frame(bad)


def test_payload_corruption_without_checksum_update_is_rejected():
    original = bytearray(encode_original_duration(120))
    newer = bytearray(encode_newer(0x0200, [0, 0, 120]))
    original[5] ^= 0x01
    newer[8] ^= 0x01
    with pytest.raises(ValueError, match="checksum"):
        validate_original_frame(original)
    with pytest.raises(ValueError, match="checksum"):
        validate_newer_frame(newer)


def test_truncation_and_trailing_bytes_are_rejected():
    original = encode_original_settings(0, 2, 5, 5)
    newer = encode_newer(0x0200, [0, 0, 120])
    for bad in (original[:-1], original + b"\x00"):
        with pytest.raises(ValueError, match="length"):
            validate_original_frame(bad)
    for bad in (newer[:-1], newer + b"\x00"):
        with pytest.raises(ValueError, match="length"):
            validate_newer_frame(bad)


def test_original_status_vector_checksum_and_bounded_fields():
    contract = ORIGINAL_AA["community_status_26"]
    frame = bytes.fromhex(contract["vector"]["frame_hex"])
    assert len(frame) == 26
    assert xor8(frame) == 0
    assert parse_original_status(frame) == contract["vector"]["expected"]
    assert contract["vector"]["expected"]["mode_settings"][3][0] == 11


def test_original_status_rejects_checksum_before_decoding():
    frame = bytearray.fromhex(ORIGINAL_AA["community_status_26"]["vector"]["frame_hex"])
    frame[-1] ^= 0x01
    with pytest.raises(ValueError, match="checksum"):
        parse_original_status(frame)


def test_original_status_rejects_other_lengths_and_bad_values():
    frame = bytearray.fromhex(ORIGINAL_AA["community_status_26"]["vector"]["frame_hex"])
    with pytest.raises(ValueError, match="length|26-byte"):
        parse_original_status(frame[:-1])
    bad_mode = bytearray(frame)
    bad_mode[4] = 4
    bad_mode[-1] = xor8(bad_mode[:-1])
    with pytest.raises(ValueError, match="mode"):
        parse_original_status(bad_mode)
    bad_battery = bytearray(frame)
    bad_battery[18] = 101
    bad_battery[-1] = xor8(bad_battery[:-1])
    with pytest.raises(ValueError, match="battery"):
        parse_original_status(bad_battery)


def test_legacy_original_tail_is_not_decoded():
    decoded = parse_original_status(bytes.fromhex(ORIGINAL_AA["community_status_26"]["vector"]["frame_hex"]))
    assert set(decoded) == {"mode_index", "battery_percent", "mode_settings"}
    undecoded = ORIGINAL_AA["community_status_26"]["explicitly_undecoded"]
    assert {row["offsets"] for row in undecoded} == {"19-21", "22-24"}


def test_pro_envelope_checksum_and_length_are_enforced_without_field_claims():
    payload = bytes(36)
    frame = with_xor(bytes([0x5A, 0xC1, 0x03, 0x00, 0x00, len(payload)]) + payload)
    assert len(frame) == PRO_STATUS["main_status"]["total_length"] == 43
    validate_pro_frame(frame)
    for bad in (frame[:-1], frame + b"\x00"):
        with pytest.raises(ValueError, match="length"):
            validate_pro_frame(bad)
    corrupted = bytearray(frame)
    corrupted[-1] ^= 0x01
    with pytest.raises(ValueError, match="checksum"):
        validate_pro_frame(corrupted)
    assert PRO_STATUS["examples"] == []
    assert "accepted_fields" not in PRO_STATUS
    assert "accepted_fields" not in PRO_STATUS["main_status"]


def discovery_prefixes(spec):
    method = next(row for row in spec["device"]["discovery"]["methods"] if row["type"] == "ble_scan")
    assert method["ble"]["local_name"]["match"] == "prefix"
    prefixes = method["ble"]["local_name"]["values"]
    assert prefixes == spec["device"]["identification"]["local_name_prefixes"]
    return prefixes


def test_original_matchers_accept_only_evidenced_p_a_s_prefixes():
    prefixes = discovery_prefixes(ORIGINAL)
    assert prefixes == ["LFTB01-P-", "LFTB01-A-", "LFTB01-S-"]
    for name in ("LFTB01-P-TEST", "LFTB01-A-TEST", "LFTB01-S-TEST"):
        assert name.startswith(tuple(prefixes))
    for name in (
        "LFTB01-SE",
        "LFTB01-SE-TEST",
        "LFTB01-Mini",
        "LFTB01-Mini-TEST",
        "LFTB01-P",
        "LFTB01-",
        "LFTB02-S-TEST",
    ):
        assert not name.startswith(tuple(prefixes))


def test_tb92_matchers_accept_only_s_and_reject_se_and_manual_only_models():
    prefixes = discovery_prefixes(NEWER)
    assert prefixes == ["LFTB02-S-"]
    assert "LFTB02-S-TEST".startswith(tuple(prefixes))
    for name in (
        "LFTB02-SE",
        "LFTB02-SE-TEST",
        "LFTB02-P-TEST",
        "LFTB02-PT-TEST",
        "LFTB02-A-TEST",
        "LFTB02-S",
        "LFTB01-P-TEST",
    ):
        assert not name.startswith(tuple(prefixes))


def test_tb92_manual_family_is_not_a_protocol_variant_label():
    models = [row["model"] for row in NEWER["device"]["variants"]]
    assert models == ["LFTB02-S (TB92 route)", "Wave Pro community 0x5A profile"]
    assert all("LFTB02-P / LFTB02-PT" not in model for model in models)
    manual_descriptions = [
        row["description"]
        for row in NEWER["helpful_urls"]
        if row.get("kind") == "manual"
    ]
    assert any("P/PT/S/A" in description for description in manual_descriptions)


def test_no_generic_entities_or_executable_writes():
    for spec in (ORIGINAL, NEWER):
        assert spec["device"]["integration"] == "identify_only"
        assert spec["device"]["testing"]["status"] == "untested"
        assert not spec.get("entities")
        for service in spec["services"]:
            for characteristic in service.get("characteristics", []):
                assert "commands" not in characteristic
                assert "format" not in characteristic


def test_motor_start_is_ordinary_and_names_the_stop():
    for block in (ORIGINAL_AA, NEWER_AA):
        power = block["power"]
        assert not power["start"].get("advanced")
        assert "stop" in power["start"]["notes"]
        assert power["stop"]["advanced"] is False
        assert "not exposed" in power["stop"]["notes"]


def test_default_restore_and_calibration_are_not_executable():
    operations = ORIGINAL["protocol_details"]["destructive_operations"]["operations"]
    operations += NEWER_AA["destructive_operations"]["operations"]
    assert all(row["advanced"] is True for row in operations)
    assert all(str(row.get("advanced_reason", "")).strip() for row in operations)
    assert all(row["executable"] is False for row in operations)
    global_default = next(row for row in operations if row["name"] == "global_default_restore")
    validate_newer_frame(bytes.fromhex(global_default["frame_hex"]))


def test_tb92_motor_calibration_uses_command_zero_with_bounded_states():
    operations = NEWER_AA["destructive_operations"]["operations"]
    calibration = next(row for row in operations if row["name"] == "motor_calibration")
    assert calibration["command_hex"] == "0000"
    assert calibration["payload_length"] == 1
    assert calibration["allowed_states"] == [0, 1, 3]
    assert calibration["advanced"] is True
    assert calibration["executable"] is False
    assert calibration["recovery"] == "unknown"
    expected = {
        0: "aa000000000100ab",
        1: "aa000000000101aa",
        3: "aa000000000103a8",
    }
    for state, frame_hex in expected.items():
        frame = encode_newer(0, [state])
        assert frame.hex() == frame_hex
        validate_newer_frame(frame)


def test_unlocated_calibration_ids_are_catalogue_only_not_operations():
    operation_ids = {row["command_hex"] for row in NEWER_AA["destructive_operations"]["operations"]}
    assert "020a" not in operation_ids
    assert "020c" not in operation_ids
    constants = NEWER_AA["destructive_operations"]["catalogue_only_constants"]["constants"]
    assert {row["command_hex"] for row in constants} == {"020a", "020c"}
    assert all(row["call_path"] == "not_located" for row in constants)
    assert all(row["executable"] is False for row in constants)


def test_version_discrepancies_are_not_unified():
    pressure = NEWER_AA["version_discrepancies"]["pressure_reminder"]
    assert pressure["official_2_3_1"]["payload_length"] == 1
    assert pressure["later_community"]["payload_length"] == 3
    assert NEWER_AA["version_discrepancies"]["later_community_only_commands"]["command_hex"] == [
        "0208",
        "0210",
        "0211",
        "0212",
        "0213",
    ]
    assert PRO_STATUS["frame"]["layout"].startswith("5A ")
    assert NEWER_AA["frame"]["layout"].startswith("AA ")
    assert ORIGINAL_AA["frame"]["layout"].startswith("AA ")


def test_xor_is_corruption_detection_not_authentication():
    for block in (ORIGINAL_AA, NEWER_AA, PRO_STATUS):
        checksum = block["frame"]["checksum"]
        assert checksum["algorithm"] == "xor8"
        assert checksum["authentication"] is False
        assert "not" in checksum["security"].lower() or "no " in checksum["security"].lower()


def test_driver_file_xor_stays_out_of_ordinary_zip_firmware_dfu():
    driver = NEWER["protocol_details"]["driver_update_boundary"]
    assert "not ordinary TB92 ZIP-based firmware" in driver["scope"]
    assert "not the original-Wave PHY route" in driver["scope"]
    integrity = driver["end_file_integrity"]
    assert integrity["algorithm"] == "xor8"
    assert integrity["width_bytes"] == 1
    assert "driver-update file" in integrity["coverage"]
    assert "not CRC32" in integrity["coverage"]
    assert driver["chunk_size_for_start_count"] == 172
    assert "big-endian" in driver["start_encoding"]
    assert "big-endian" in driver["data_encoding"]
    assert driver["executable"] is False
    assert driver["flash_instructions"] is False

    dfu = NEWER["features"][0]["dfu"]
    assert dfu["mechanisms"] == ["unknown"]
    assert dfu["image"]["format"].startswith("ZIP-based DFU package")
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["image"]["algorithm"] == "unknown"
    assert dfu["enter"]["how"] == "unknown"
    assert "command" not in dfu["enter"]
    assert dfu["recovery"]["interrupted"] == "unknown"
    assert "services" not in dfu
    assert "chunk_size_for_start_count" not in dfu
    assert "end_file_integrity" not in dfu


def test_original_phy_update_route_is_non_executable_and_has_no_stack_guesses():
    dfu = ORIGINAL["features"][0]["dfu"]
    assert dfu["mechanisms"] == ["phyplus_ota"]
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["image"]["algorithm"] == "unknown"
    assert dfu["image"]["source"] == "unknown"
    assert dfu["enter"]["how"] == "unknown"
    assert "command" not in dfu["enter"]
    assert "local_names" not in dfu["dfu_mode"]
    assert "local_name_prefix" not in dfu["dfu_mode"]
    assert "service_uuids" not in dfu["dfu_mode"]
    assert "address_offset" not in dfu["dfu_mode"]
    assert dfu["recovery"]["interrupted"] == "unknown"
    assert "services" not in dfu
    assert "distinct from TB92's ZIP-based firmware DFU flow" in dfu["notes"]
    assert "Do not borrow their chunking" in dfu["notes"]


def test_pairing_reset_and_rejoin_answer_explicitly():
    for spec in (ORIGINAL, NEWER):
        assert spec["device"]["pairing"]["required"] == "unknown"
        assert spec["device"]["pairing"]["security_mode"] == "unknown"
        assert spec["device"]["setup"]["factory_reset"]["applicable"] == "unknown"
        assert spec["device"]["setup"]["rejoin"]["in_place_supported"] is True
        assert spec["device"]["setup"]["rejoin"]["requires_factory_reset"] is False
        assert spec["device"]["setup"]["credentials"]["wifi_passphrase_protection"] == "not_applicable"
        assert spec["device"]["setup"]["credentials"]["issued_to_client"] == []


def test_vibration_strength_is_ordinary_and_driver_update_is_advanced():
    combined = next(
        row for row in NEWER_AA["mode_settings"]["layouts"]
        if row["operation"] == "set_combined_mode"
    )
    assert "vibration_strength" in combined["payload"]
    original_combined = ORIGINAL_AA["combined_mode_settings"]
    driver = NEWER["protocol_details"]["driver_update_boundary"]
    for row in (combined, original_combined):
        assert not row.get("advanced")
        assert str(row["notes"]).strip()
    assert driver["advanced"] is True
    assert str(driver["advanced_reason"]).strip()


def test_both_dialects_carry_a_motor_safety_advisory():
    for spec in (ORIGINAL, NEWER):
        advisory = spec["device"]["safety_advisory"]
        assert advisory["severity"] in {"caution", "warning", "danger"}
        assert "stop" in advisory["detail"]
