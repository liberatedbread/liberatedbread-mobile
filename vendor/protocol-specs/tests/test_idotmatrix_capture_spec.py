import base64
from pathlib import Path
import struct
import zlib

import yaml


HEADER = struct.Struct("<HBBBIIHB")
PUBLIC_PAYLOADS = (
    (
        bytes.fromhex(
            "01 00 00 01 00 00 01 ff 1e 1e 00 00 00 00 02 ff ff ff "
            "00 00 00 00 00 00 00 1c 22 30 2c 22 32 6c 00 00"
        ),
        0x10907EC7,
    ),
    (
        base64.b64decode(
            "AwAAAQAAAf///wAAAAAF////AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP////8AAAX///8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/////wAABf///wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAD/////AAA="
        ),
        0xE72B5848,
    ),
)


def draw_pixel(mode, red, green, blue, x, y):
    return bytes([0x0A, 0x00, 0x05, 0x01, mode, red, green, blue, x, y])


def make_frame(command, payload, chunk_flag=0, delay=0, material_type=12):
    checksum = zlib.crc32(payload) & 0xFFFFFFFF
    header = HEADER.pack(
        16 + len(payload),
        command,
        0,
        chunk_flag,
        len(payload),
        checksum,
        delay,
        material_type,
    )
    return header + payload


def decode_gatt_properties(property_byte):
    properties = set()
    if property_byte & 0x02:
        properties.add("read")
    if property_byte & 0x04:
        properties.add("write_without_response")
    if property_byte & 0x08:
        properties.add("write")
    if property_byte & 0x10:
        properties.add("notify")
    return properties


def test_public_draw_pixel_vector():
    vector = draw_pixel(0, 255, 0, 0, 31, 31)
    assert vector == bytes.fromhex("0a 00 05 01 00 ff 00 00 1f 1f")
    assert (vector[4], vector[5:8], vector[8], vector[9]) == (
        0,
        b"\xff\x00\x00",
        31,
        31,
    )


def test_sanitized_public_payload_crcs_and_lengths():
    assert [len(payload) for payload, _ in PUBLIC_PAYLOADS] == [34, 218]
    for payload, expected_crc in PUBLIC_PAYLOADS:
        assert zlib.crc32(payload) == expected_crc
        frame_length = 16 + len(payload)
        header = HEADER.pack(
            frame_length, 2, 0, 0, len(payload), expected_crc, 0, 12
        )
        decoded = HEADER.unpack(header)
        assert decoded[0] == frame_length
        assert decoded[4] == len(payload)
        assert decoded[5] == expected_crc


def test_discovery_declares_idm_name_but_no_advertised_service():
    spec = (
        Path(__file__).parents[1] / "device-specs/devices/idotmatrix.yaml"
    ).read_text()
    identity = spec.split("  identification:", 1)[1].split("  discovery:", 1)[0]
    discovery = spec.split("  discovery:", 1)[1].split("  setup:", 1)[0]
    assert "service_uuids" not in identity
    assert "service_uuids" not in discovery
    assert 'local_name_prefix: "IDM-"' in identity
    assert 'value: "IDM-"' in discovery
    assert 'uuid: "000000fa-0000-1000-8000-00805f9b34fb"' in spec


def test_independent_payload_only_crc_and_little_endian_lengths():
    payload = bytes(range(34))
    frame = make_frame(2, payload)
    assert len(frame) == 50
    assert frame[:2] == (50).to_bytes(2, "little")
    assert struct.unpack_from("<I", frame, 5)[0] == 34
    assert struct.unpack_from("<I", frame, 9)[0] == zlib.crc32(payload)
    assert frame[16:] == payload
    assert zlib.crc32(frame[:16]) != struct.unpack_from("<I", frame, 9)[0]


def test_capture_gatt_property_bytes():
    assert decode_gatt_properties(0x0C) == {"write", "write_without_response"}
    assert decode_gatt_properties(0x10) == {"notify"}
    assert "read" not in decode_gatt_properties(0x10)


def test_primary_service_expansion():
    assert f"{0x00FA:08x}-0000-1000-8000-00805f9b34fb" == (
        "000000fa-0000-1000-8000-00805f9b34fb"
    )


def load_spec():
    path = Path(__file__).parents[1] / "device-specs/devices/idotmatrix.yaml"
    return yaml.safe_load(path.read_text(encoding="utf-8"))


def raw_rgb_frames(pixels):
    size = 4096
    return [
        struct.pack("<HBBBI", 9 + len(chunk), 0, 0, 2 if start else 0, len(pixels)) + chunk
        for start in range(0, len(pixels), size)
        for chunk in [pixels[start : start + size]]
    ]


def test_raw_rgb_frames_use_the_nine_byte_header():
    upload = load_spec()["protocol_details"]["raw_rgb_upload"]
    for name, example in upload["examples"].items():
        width, height = map(int, name.split("x"))
        pixels = b"\xff\x00\x00" * (width * height)
        frames = raw_rgb_frames(pixels)
        assert len(pixels) == example["total_length"]
        assert [len(f) for f in frames] == example["frame_lengths"]
        assert frames[0][: upload["header_bytes"]].hex() == example["first_header_hex"]
        assert [f[4] for f in frames] == [0] + [2] * (len(frames) - 1)
        assert b"".join(f[9:] for f in frames) == pixels


def test_encoded_upload_repeats_the_whole_file_crc():
    example = load_spec()["protocol_details"]["encoded_upload_example"]
    body = bytes(4097)
    assert f"{zlib.crc32(body):08x}" == example["crc32"]
    assert [16 + len(body[i : i + 4096]) for i in (0, 4096)] == example["frame_lengths"]


def test_public_text_payloads_match_the_text_layout():
    text = load_spec()["protocol_details"]["text_upload"]
    fields = text["metadata"]
    assert sum(f["length"] for f in fields.values()) == text["metadata_bytes"] == 14
    for (payload, _), tag in zip(PUBLIC_PAYLOADS, (2, 5), strict=True):
        count = int.from_bytes(payload[:2], "little")
        size = text["tags"][tag]["bitmap_bytes"]
        assert payload[fields["constant_one"]["offset"]] == 1
        assert len(payload) == 14 + count * (4 + size)
        for i in range(count):
            start = 14 + i * (4 + size)
            assert payload[start : start + 4] == bytes([tag, 0xFF, 0xFF, 0xFF])
    for entry in text["tags"].values():
        width, height = map(int, entry["cell"].split("x"))
        assert width * height // 8 == entry["bitmap_bytes"]


def test_reply_status_values_differ_between_upload_kinds():
    status = load_spec()["protocol_details"]["replies"]["status"]
    assert status["encoded_upload"]["values"][1] == "send the next chunk"
    assert status["diy_upload"]["values"][2] == "send the next chunk"
    assert 2 not in status["encoded_upload"]["values"]


def test_factory_reset_steps_are_marked_advanced():
    service = next(s for s in load_spec()["services"] if s["uuid"].startswith("000000fa"))
    commands = service["characteristics"][0]["commands"]
    for name in ("reset_step_1", "reset_step_2"):
        assert commands[name]["advanced"] is True
        assert commands[name]["advanced_reason"]
