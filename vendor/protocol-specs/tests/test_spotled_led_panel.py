"""Independent SPOTLED frame transcriptions using only the standard library."""

from hashlib import sha256
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "spotled-led-panel.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def checksum(data: bytes) -> int:
    total = sum(data)
    return ((~total) + 1) & 0xFF if total > 0xFF else total


def test_empty_data_header_matches_spec_vector():
    vector = bytes.fromhex(DETAILS["test_vectors"]["empty_data_header_hex"])
    expected = DETAILS["test_vectors"]["empty_data_header_expected"]

    header_length = (15).to_bytes(4, "big")
    command_type = (0x8004).to_bytes(2, "big")
    serial = (1).to_bytes(4, "big")
    content_length = (0).to_bytes(4, "big")
    covered = header_length + command_type + serial + content_length
    encoded = covered + bytes([checksum(covered)])

    assert encoded == vector
    assert len(encoded) == expected["header_length"]
    assert int.from_bytes(encoded[4:6], "big") == expected["command_type"]
    assert int.from_bytes(encoded[6:10], "big") == expected["serial"]
    assert int.from_bytes(encoded[10:14], "big") == expected["content_length"]
    assert encoded[-1] == expected["checksum"]


def test_checksum_preserves_small_sum_and_negates_overflow():
    assert checksum(bytes([0x80, 0x04, 0x0F])) == 0x93
    assert checksum(bytes([0xFF, 0x02])) == 0xFF
    assert checksum(bytes([0xFF, 0x03])) == 0xFE


def value_at(raw: bytes, field: dict) -> int:
    return int.from_bytes(
        raw[field["offset"] : field["offset"] + field["length"]],
        field.get("endianness", "big"),
    )


def assert_transfer_response(
    vector_hex: str, expected: dict, layout: dict
) -> bytes:
    raw = bytes.fromhex(vector_hex)

    assert value_at(raw, layout["total_length"]) == len(raw)
    assert value_at(raw, layout["response_type"]) == expected["response_type"]
    assert value_at(raw, layout["serial"]) == expected["serial"]
    assert value_at(raw, layout["command_type"]) == expected["command_type"]
    if "status" in layout:
        assert value_at(raw, layout["status"]) == expected["status"]
        assert expected["status"] == layout["status"]["success_value"] == 0
    else:
        assert layout["status_present"] is False
    return raw


def test_query_transfer_and_continue_response_scopes_are_disjoint():
    responses = DETAILS["legacy_responses"]
    query_types = set(responses["query_layout"]["response_types"])
    transfer_types = set(responses["transfer_ack_layout"]["response_types"])
    continue_types = set(responses["continue_layout"]["response_types"])

    assert query_types == {17, 19, 21, 27}
    assert transfer_types == {2, 4}
    assert continue_types == {255}
    assert query_types.isdisjoint(transfer_types | continue_types)
    assert transfer_types.isdisjoint(continue_types)


def test_version_and_buffer_size_capture_vectors():
    vectors = DETAILS["test_vectors"]
    responses = DETAILS["legacy_responses"]
    layout = responses["query_layout"]

    version = bytes.fromhex(vectors["version_response_hex"])
    version_expected = vectors["version_expected"]
    assert len(version) == version_expected["full_frame_bytes"] == 15
    assert value_at(version, layout["total_length"]) == len(version)
    assert value_at(version, layout["response_type"]) == version_expected["response_type"] == 17
    assert value_at(version, layout["serial"]) == version_expected["serial"] == 0
    assert value_at(version, layout["status"]) == version_expected["status"] == 0
    fields = responses["version"]["fields"]
    assert value_at(version, fields["hardware_type"]) == 24
    assert value_at(version, fields["hardware_version"]) == 0x000100A0
    assert value_at(version, fields["firmware_version"]) == 0x0221018A
    assert len(version) - 2 == version_expected["trimmed_decoder_payload_bytes"] == 13

    buffer_size = bytes.fromhex(vectors["buffer_size_response_hex"])
    buffer_expected = vectors["buffer_size_expected"]
    assert len(buffer_size) == buffer_expected["full_frame_bytes"] == 9
    assert value_at(buffer_size, layout["total_length"]) == len(buffer_size)
    assert value_at(buffer_size, layout["response_type"]) == buffer_expected["response_type"] == 21
    assert value_at(buffer_size, layout["serial"]) == buffer_expected["serial"] == 5
    assert value_at(buffer_size, layout["status"]) == buffer_expected["status"] == 0
    capacity = responses["receive_capacity"]["fields"]["capacity_bytes"]
    assert value_at(buffer_size, capacity) == buffer_expected["receive_window_bytes"] == 7280
    assert len(buffer_size) - 2 == buffer_expected["trimmed_decoder_payload_bytes"] == 7


def test_display_info_response_matches_capture_derived_fields():
    raw = bytes.fromhex(DETAILS["test_vectors"]["display_info_response_hex"])
    expected = DETAILS["test_vectors"]["display_info_expected"]
    responses = DETAILS["legacy_responses"]
    layout = responses["query_layout"]
    fields = responses["display_info"]["fields"]

    assert 19 in layout["response_types"]
    assert value_at(raw, layout["total_length"]) == len(raw) == 13
    assert value_at(raw, layout["response_type"]) == 19
    for name in (
        "width",
        "height",
        "color_type",
        "advertised_max_frames",
        "brightness",
        "word_stock",
    ):
        assert value_at(raw, fields[name]) == expected[name]
    assert value_at(raw, layout["serial"]) == expected["serial"]
    assert value_at(raw, layout["status"]) == expected["status"]
    assert expected["status"] == layout["status"]["success_value"] == 0


def test_start_and_finish_acknowledgements_parse_status_and_command_type():
    vectors = DETAILS["test_vectors"]
    responses = DETAILS["legacy_responses"]
    acknowledgements = responses["transfer_acknowledgements"]

    for command, vector, expected in (
        ("sending_data_start", "start_response_hex", "start_expected"),
        ("sending_data_finish", "finish_response_hex", "finish_expected"),
    ):
        acknowledgement = acknowledgements[command]
        raw = assert_transfer_response(
            vectors[vector], vectors[expected], responses["transfer_ack_layout"]
        )
        assert len(raw) == acknowledgement["full_frame_bytes"] == 7
        assert vectors[expected]["response_type"] == acknowledgement["response_type"]


def test_continue_response_resume_offset_is_device_supplied():
    vectors = DETAILS["test_vectors"]
    expected = vectors["continue_expected"]
    responses = DETAILS["legacy_responses"]
    raw = assert_transfer_response(
        vectors["continue_response_hex"], expected, responses["continue_layout"]
    )
    flow = responses["flow_control"]

    assert len(raw) == flow["continue_full_frame_bytes"] == 10
    assert expected["response_type"] == flow["continue_response_type"] == 255
    assert expected["command_type"] == 0x8004
    assert value_at(raw, flow["continue_resume_offset"]) == expected["resume_offset"]
    assert expected["resume_offset"] == flow["confirmed_resume_offset"] == 7280



def test_capability_response_matches_captured_u16_fields():
    vectors = DETAILS["test_vectors"]
    raw = bytes.fromhex(vectors["capability_response_hex"])
    expected = vectors["capability_expected"]
    responses = DETAILS["legacy_responses"]
    layout = responses["query_layout"]
    capability = responses["animation_text_capability"]

    assert capability["response_type"] == 27
    assert capability["full_frame_bytes"] == len(raw) == 9
    assert value_at(raw, layout["total_length"]) == len(raw)
    assert value_at(raw, layout["response_type"]) == 27
    assert value_at(raw, layout["serial"]) == expected["serial"]
    assert value_at(raw, layout["status"]) == expected["status"] == 0
    for name in ("animation_frame_capacity", "character_capacity"):
        assert value_at(raw, capability["fields"][name]) == expected[name]
    assert capability["fields"]["optional_storage_bytes"]["offset"] == len(raw)
    assert capability["fields"]["optional_storage_bytes"]["verification"] == "reported"



def animation_record(record_type: int, fields: bytes) -> bytes:
    covered = (7 + len(fields)).to_bytes(4, "big") + record_type.to_bytes(
        2, "big"
    ) + fields
    return covered + bytes([checksum(covered)])


def build_three_frame_payload(vector: dict) -> bytes:
    width = vector["width"]
    height = vector["height"]
    frames = []
    for rgb in vector["frame_rgb"]:
        bitmap = bytes(rgb) * (width * height)
        fields = (
            width.to_bytes(2, "big")
            + height.to_bytes(2, "big")
            + bytes([vector["depth"]])
            + bitmap
        )
        frames.append(animation_record(96, fields))

    content = (
        animation_record(11, len(frames).to_bytes(2, "big"))
        + b"".join(frames)
        + animation_record(
            7, bytes([vector["time_type"]]) + vector["delay_ms"].to_bytes(2, "big")
        )
        + animation_record(8, bytes([vector["effect"]]))
    )
    covered = (
        (15).to_bytes(4, "big")
        + (0x8004).to_bytes(2, "big")
        + vector["serial"].to_bytes(4, "big")
        + len(content).to_bytes(4, "big")
    )
    return covered + bytes([checksum(covered)]) + content


def test_three_frame_animation_payload_matches_synthetic_vector():
    vector = DETAILS["animation_upload"]["synthetic_three_frame_vector"]
    payload = build_three_frame_payload(vector)

    assert len(payload) == vector["total_bytes"] == 13902
    assert len(payload) - 15 == vector["content_bytes"] == 13887
    assert payload[:15].hex(" ") == vector["header_hex"]
    assert int.from_bytes(payload[10:14], "big") == vector["content_bytes"]
    assert payload[14] == checksum(payload[:14])
    assert sha256(payload).hexdigest() == vector["full_payload_sha256"]

    offset = 15
    animation_size = 9
    assert payload[offset : offset + animation_size].hex(" ") == vector[
        "frame_animation_record_hex"
    ]
    assert payload[offset + 9 : offset + 9 + 24].hex(" ") == vector[
        "first_frame_prefix_hex"
    ]
    offset += animation_size

    for rgb in vector["frame_rgb"]:
        record_length = int.from_bytes(payload[offset : offset + 4], "big")
        assert record_length == 4620
        assert int.from_bytes(payload[offset + 4 : offset + 6], "big") == 96
        assert int.from_bytes(payload[offset + 6 : offset + 8], "big") == 96
        assert int.from_bytes(payload[offset + 8 : offset + 10], "big") == 16
        assert payload[offset + 10] == 24
        assert payload[offset + 11 : offset + 14] == bytes(rgb)
        assert payload[offset + record_length - 1] == checksum(
            payload[offset : offset + record_length - 1]
        )
        offset += record_length

    assert payload[offset : offset + 10].hex(" ") == vector["time_record_hex"]
    offset += 10
    assert payload[offset : offset + 8].hex(" ") == vector[
        "special_effect_record_hex"
    ]
    offset += 8
    assert offset == len(payload)
    assert vector["receive_window_bytes"] == 40 * 182 == 7280
    assert len(payload[: vector["receive_window_bytes"]]) == 7280


def data_payload(serial: int, content: bytes) -> bytes:
    covered = (
        (15).to_bytes(4, "big")
        + (0x8004).to_bytes(2, "big")
        + serial.to_bytes(4, "big")
        + len(content).to_bytes(4, "big")
    )
    return covered + bytes([checksum(covered)]) + content


def test_text_upload_matches_synthetic_vector():
    text = DETAILS["text_upload"]
    vector = text["synthetic_vector"]
    code_unit = vector["code_unit"].to_bytes(2, "big")
    # A hollow square: full first and last rows, only the edge bits between.
    bitmap = b"\xff\xff" + b"\x80\x01" * 14 + b"\xff\xff"
    glyph = animation_record(
        13, b"\x01\x00\x10\x00\x10" + code_unit + bytes([len(bitmap)]) + bitmap
    )
    assert glyph.hex(" ") == vector["glyph_record_hex"]
    assert len(glyph) == 15 + len(bitmap) == 47

    fields = text["glyph_record"]["fields"]
    assert value_at(glyph, fields["width"]) == value_at(glyph, fields["height"]) == 16
    assert value_at(glyph, fields["code_unit"]) == vector["code_unit"]
    assert value_at(glyph, fields["bitmap_bytes"]) == len(bitmap)
    assert glyph[fields["bitmap"]["offset"] : -1] == bitmap

    stock = animation_record(5, b"\x00\x01")
    assert stock.hex(" ") == vector["word_stock_record_hex"]
    assert len(stock) == text["word_stock_record"]["record_bytes"]
    payload = data_payload(vector["glyph_serial"], stock + glyph)
    assert payload[:15].hex(" ") == vector["glyph_header_hex"]

    character = animation_record(2, bytes(vector["rgb"])) + animation_record(3, code_unit)
    content = (
        animation_record(4, vector["text_length"].to_bytes(2, "big") + b"\x01")
        + character * vector["text_length"]
        + animation_record(7, b"\x00" + vector["delay_ms"].to_bytes(2, "big"))
        + animation_record(8, bytes([vector["effect"]]))
    )
    payload = data_payload(vector["string_serial"], content)
    assert payload.hex(" ") == vector["string_payload_hex"]


def test_colour_type_128_packs_two_green_bits():
    mode = DETAILS["colour_types"]["values"][128]
    assert mode["pixel_format"] == "RGB323"

    def pack(red: int, green: int, blue: int) -> str:
        value = (red * 7 // 255) << 5 | (green * 3 // 255) << 3 | blue * 7 // 255
        return f"{value:02x}"

    assert {
        "red": pack(255, 0, 0),
        "green": pack(0, 255, 0),
        "blue": pack(0, 0, 255),
        "white": pack(255, 255, 255),
    } == mode["examples_hex"]


def test_app_serials_are_sign_extended_from_one_byte():
    for serial, wire in DETAILS["app_differences"]["serial_examples_hex"].items():
        signed = serial - 256 if serial > 127 else serial
        assert signed.to_bytes(2, "big", signed=True).hex() == wire["command"]
        assert signed.to_bytes(4, "big", signed=True).hex() == wire["data"]


def test_ota_data_characteristic_has_no_notify():
    ota = next(s for s in SPEC["services"] if s["uuid"].startswith("0000ff10"))
    properties = {c["uuid"][:8]: c["properties"] for c in ota["characteristics"]}
    assert properties == {
        "0000ff11": ["write_without_response", "notify"],
        "0000ff12": ["write_without_response"],
    }
