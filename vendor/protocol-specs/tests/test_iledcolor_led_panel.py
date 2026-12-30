"""Check iLEDColor packet checksums and advertised-geometry offsets."""

from hashlib import sha256
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "iledcolor-led-panel.yaml").read_text(encoding="utf-8")
)


def _commands():
    service = SPEC["services"][0]
    return {
        name: command
        for characteristic in service["characteristics"]
        for name, command in characteristic.get("commands", {}).items()
    }


def _crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82F63B78 if crc & 1 else 0)
    return crc ^ 0xFFFFFFFF


def _native_stream(native: dict) -> bytes:
    """Encode the worked example: item CRC, programme header, address table, item."""
    item = bytes.fromhex(native["item_header_hex"])
    for rgb in native["frame_rgb"]:
        item += bytes(rgb) * (32 * 64)
    item += bytes.fromhex(native["duration_example_hex"])
    return (
        _crc32c(item).to_bytes(4, "big")
        + bytes.fromhex(native["programme_header_hex"])
        + bytes.fromhex(native["partition_address_table_hex"])
        + item
    )


def _assert_big_endian_sum(packet: list[int]) -> None:
    assert sum(packet[:-2]) & 0xFFFF == (packet[-2] << 8) | packet[-1]


def test_fixed_command_checksums():
    commands = _commands()
    for name in ("connect", "test_pass_default", "end_stream"):
        command = commands[name]
        assert command["verification"] == "confirmed"
        _assert_big_endian_sum(command["value"])

    assert commands["connect"]["value"] == list(bytes.fromhex("54 0d 00 03 00 00 64"))
    assert commands["end_stream"]["value"] == list(bytes.fromhex("54 01 00 03 01 00 59"))


def test_advertised_geometry_offsets():
    feature = SPEC["features"][0]
    advertisement = feature["resolution_advertisement"]
    manufacturer_value = bytes.fromhex("42 44 02 00 40 00 20 03 00 00 0d 00 3d 00 44 00 00 00")

    # schema.json: each offset is ONE byte of the manufacturer-data value,
    # which is how the mobile client reads it. The u16 fields are big-endian,
    # so the declared offsets must be their low bytes.
    width = manufacturer_value[advertisement["width_offset"]]
    height = manufacturer_value[advertisement["height_offset"]]
    assert (width, height) == (32, 64)
    assert advertisement["company_id"] == 0x5401
    assert feature["resolution_source"] == "device_reported"
    assert feature["animation"] is True


def test_vendor_native_animation_uses_raw_rgb_frames():
    upload = SPEC["protocol_details"]["live_upload"]
    native = upload["native_animation_example"]
    assert native["item_type"] == 2
    assert native["frames"] == 3
    assert native["pixel_format"] == "RGB row-major, 3 bytes per pixel"
    assert native["duration_bytes_per_frame"] == 2
    assert native["duration_endian"] == "big"
    assert native["duration_unit"] == "frames_per_second"
    assert native["duration_example_hex"] == "000100010001"
    assert native["item_header_bytes"] == 22
    assert native["item_bytes"] == 18460
    assert native["stream_body_bytes"] == 18484
    assert native["logical_transfer_bytes"] == 18508
    assert native["item_bytes"] == (native["item_header_bytes"] + 3 * 32 * 64 * 3 + 3 * 2)
    assert native["stream_body_bytes"] == 4 + 4 + 16 + native["item_bytes"]
    assert native["logical_transfer_bytes"] == (
        native["start_packet_bytes"] + native["stream_body_bytes"] + native["end_packet_bytes"]
    )
    assert native["transport_bytes_with_chunk_headers"] == (
        native["logical_transfer_bytes"] + native["chunks"] * native["chunk_packet_overhead_bytes"]
    )
    assert native["chunks"] == 38
    assert native["chunk_payload_bytes"] == 492
    assert "restored the old program" in upload["legacy_acknowledged_gif_example"]["caveat"]


def test_crc32c_check_value():
    assert _crc32c(b"123456789") == 0xE3069283


def test_native_stream_encodes_to_the_documented_crc_length_and_hash():
    native = SPEC["protocol_details"]["live_upload"]["native_animation_example"]
    stream = _native_stream(native)
    assert len(stream) == native["stream_body_bytes"]
    assert stream[:4].hex() == native["item_data_crc32c"]
    assert sha256(stream).hexdigest() == native["stream_body_sha256"]

    size = native["chunk_payload_bytes"]
    chunks = [stream[i : i + size] for i in range(0, len(stream), size)]
    assert len(chunks) == native["chunks"]
    assert len(chunks[-1]) == native["last_chunk_payload_bytes"]
    # handle 00, length = payload + 8, u32 sequence, u16 chunk length
    first = b"\x54\x00" + (size + 8).to_bytes(2, "big") + bytes(4) + size.to_bytes(2, "big")
    assert first.hex() == native["first_chunk_header_hex"]


def _item_header(
    item_type: int, frames: int, stay: int, width: int = 32, height: int = 64
) -> bytes:
    """The vendor plugin's item header: one layout for every item type."""
    box = b"".join(v.to_bytes(2, "big") for v in (0, 0, width, height))
    return (
        box
        + bytes(3)
        + bytes([item_type])
        + frames.to_bytes(2, "big")
        + bytes([0, 1, stay, 0, 100])
        + bytes(3)
    )


def test_still_program_uses_the_22_byte_item_header():
    upload = SPEC["protocol_details"]["live_upload"]
    still = upload["still_program_example"]
    header = _item_header(item_type=1, frames=1, stay=50)
    assert header.hex() == still["item_header_hex"]
    assert len(header) == still["item_header_bytes"] == upload["item_layouts"]["header_bytes"] == 22
    # The animation example uses the same layout.
    assert _item_header(2, 3, 1).hex() == upload["native_animation_example"]["item_header_hex"]

    item = header + bytes(still["frame_rgb"][0]) * (32 * 64)
    assert len(item) == still["item_bytes"]
    crc = _crc32c(item).to_bytes(4, "big")
    assert crc.hex() == still["item_data_crc32c"]
    stream = crc + b"\x01" + bytes(19) + item
    assert len(stream) == still["stream_body_bytes"]
    assert sha256(stream).hexdigest() == still["stream_body_sha256"]
    chunks, rest = divmod(len(stream), still["chunk_payload_bytes"])
    assert (chunks + 1, rest) == (still["chunks"], still["last_chunk_payload_bytes"])

    start = b"\x54\x06\x00\x0d" + crc + len(stream).to_bytes(4, "big") + bytes(3)
    start += (sum(start) & 0xFFFF).to_bytes(2, "big")
    assert start.hex() == still["start_request_hex"]


def test_item_header_fields_cover_the_header_without_gaps():
    layout = SPEC["protocol_details"]["live_upload"]["item_layouts"]
    size = {"uint8": 1, "uint16": 2}
    end = 0
    for field in layout["header_fields"]:
        assert field["offset"] == end
        end += field["length"] if "length" in field else size[field["type"]]
    assert end == layout["header_bytes"]


def test_the_still_that_was_sent_is_marked_as_two_bytes_short():
    sent = SPEC["protocol_details"]["live_upload"]["static_program_example"]
    assert len(sent["metadata_u16_be"]) * 2 == sent["item_header_bytes"] == 20
    assert sent["image_data_bytes"] == 20 + 32 * 64 * 3
    assert "not a layout to copy" in " ".join(sent["notes"].split())


def test_live_upload_record_stays_apart_from_the_worked_example():
    upload = SPEC["protocol_details"]["live_upload"]
    live = upload["native_animation_live_result"]
    packet = bytes.fromhex(live["start_request_hex"])
    assert packet[4:8].hex() == live["item_data_crc32c"]
    assert int.from_bytes(packet[8:12], "big") == live["stream_body_bytes"]
    assert live["stream_body_bytes"] == 24 + live["item_bytes"]
    assert sum(packet[:-2]) & 0xFFFF == int.from_bytes(packet[-2:], "big")
    example = upload["native_animation_example"]
    assert example["item_data_crc32c"] != live["item_data_crc32c"]
    assert "result" not in example


def test_continue_reply_declares_a_shorter_length_than_other_replies():
    responses = SPEC["protocol_details"]["live_upload"]["responses"]
    for name, text in responses.items():
        packet = bytes.fromhex(text)
        _assert_big_endian_sum(list(packet))
        declared = int.from_bytes(packet[2:4], "big")
        body = len(packet) - 4
        assert declared == (body - 2 if name == "continue_first_chunk" else body), name


def test_end_stream_is_sent_with_the_bulk_data():
    command, data = SPEC["services"][0]["characteristics"][:2]
    assert "end_stream" not in command["commands"]
    assert data["uuid"].startswith("0000a952")
    assert "end_stream" in data["commands"]


def test_start_request_vector_matches_documented_transfer():
    native = SPEC["protocol_details"]["live_upload"]["native_animation_example"]
    request = native["start_request"]
    packet = bytes.fromhex(request["packet_hex"])
    assert len(packet) == native["start_packet_bytes"] == 17
    assert packet[:4] == bytes.fromhex("54 06 00 0d")
    assert packet[4:8].hex() == native["item_data_crc32c"]
    # Only the stream body is announced, not the start and end packets.
    assert int.from_bytes(packet[8:12], "big") == native["stream_body_bytes"]
    assert packet[12:15] == bytes(3)
    assert request["payload_hex"] == packet[4:-2].hex()
    assert sum(packet[:-2]) & 0xFFFF == int.from_bytes(packet[-2:], "big")


def test_guide_default_password_checksum_matches_spec():
    packet = _commands()["test_pass_default"]["value"]
    _assert_big_endian_sum(packet)
    guide = (ROOT / "docs" / "devices" / "iledcolor-led-panel.md").read_text(encoding="utf-8")
    expected = " ".join(f"{byte:02x}" for byte in packet)
    assert expected in guide
    assert "54 0f 00 08 00 00 00 00 00 00 00 6f" not in guide


def test_display_power_frames_and_switch_preserve_write_properties():
    commands = _commands()
    for name, enable in (("display_power_on", 1), ("display_power_off", 0)):
        packet = commands[name]["value"]
        assert len(packet) == 15
        assert packet[:4] == [0x54, 0x0A, 0x00, 0x0B]
        assert packet[4] == enable
        assert packet[5:13] == [0] * 8
        assert commands[name]["verification"] == "reported"
        _assert_big_endian_sum(packet)

    switch = next(entity for entity in SPEC["entities"] if entity["name"] == "Display Power")
    assert switch["platform"] == "switch"
    assert switch["commands"] == {
        "turn_on": "display_power_on",
        "turn_off": "display_power_off",
    }
    service = SPEC["services"][0]
    assert service["characteristics"][0]["properties"] == ["write_without_response"]
    assert service["characteristics"][1]["properties"] == ["write_without_response"]
