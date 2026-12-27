"""Independent offline checks for the EcoTech Mobius protocol spec.

The wire codec below is transcribed from the YAML using only the Python
standard library. It imports neither public Mobius implementations nor any
repository helper. PyYAML is used only to read the spec and pytest only to run
the checks. No BLE stack or aquarium hardware is contacted.
"""

from __future__ import annotations

import ipaddress
import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "ecotech-mobius.yaml"

RX_DATA = "01ff0101-ba5e-f4ee-5ca1-eb1e5e4b1ce0"
RX_FINAL = "01ff0102-ba5e-f4ee-5ca1-eb1e5e4b1ce0"
TX_DATA = "01ff0103-ba5e-f4ee-5ca1-eb1e5e4b1ce0"
TX_FINAL = "01ff0104-ba5e-f4ee-5ca1-eb1e5e4b1ce0"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def details(spec) -> dict:
    return spec["protocol_details"]


@pytest.fixture(scope="module")
def vectors(details) -> dict:
    return details["test_vectors"]


@pytest.fixture(scope="module")
def commands(spec) -> dict[str, dict]:
    return {
        name: command
        for service in spec["services"]
        for characteristic in service.get("characteristics", [])
        for name, command in characteristic.get("commands", {}).items()
    }


def crc16_ccitt_false(data: bytes) -> int:
    """protocol_details.frame.crc, expressed bitwise without lookup tables."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            else:
                crc = (crc << 1) & 0xFFFF
    return crc


def checked_u8(name: str, value: int) -> int:
    if not 0 <= value <= 0xFF:
        raise ValueError(f"{name} does not fit u8")
    return value


def encode_get_attribute(
    attribute_id: int, index: int = 0, count: int = 1, *, wide: bool = False
) -> bytes:
    """protocol_details.attribute_codec.get request payload."""
    if wide:
        return struct.pack("<HHH", attribute_id, index, count)
    if count == 0xFFFF:
        count = 0xFF
    return struct.pack("<H", attribute_id) + bytes(
        [checked_u8("index", index), checked_u8("count", count)]
    )


def encode_set_attribute(
    attribute_id: int, values: list[bytes], index: int = 0, *, wide: bool = False
) -> bytes:
    """protocol_details.attribute_codec.set, including common-length padding."""
    if not values:
        raise ValueError("a Set needs at least one value")
    element_length = max(map(len, values))
    padded = [value + bytes(element_length - len(value)) for value in values]
    if wide:
        header = struct.pack("<HHHH", attribute_id, index, len(values), element_length)
    else:
        header = struct.pack("<H", attribute_id) + bytes(
            [
                checked_u8("index", index),
                checked_u8("count", len(values)),
                checked_u8("element length", element_length),
            ]
        )
    return header + b"".join(padded)


def build_frame(
    op_group: int, op_code: int, message_id: int, reserved: bytes, payload: bytes
) -> bytes:
    """protocol_details.frame.layout and CRC coverage."""
    if len(reserved) != 2:
        raise ValueError("reserved is exactly two bytes")
    body = struct.pack("<BBH2sH", op_group, op_code, message_id, reserved, len(payload))
    body += payload
    return b"\x02" + body + struct.pack("<H", crc16_ccitt_false(body))


def parse_frame(raw: bytes) -> dict:
    """Strict parser implementing protocol_details.frame.validation."""
    if len(raw) < 11 or raw[0] != 0x02:
        raise ValueError("bad magic or short frame")
    payload_length = struct.unpack_from("<H", raw, 7)[0]
    if len(raw) != payload_length + 11:
        raise ValueError("declared length does not match complete frame")
    payload_end = 9 + payload_length
    expected_crc = struct.unpack_from("<H", raw, payload_end)[0]
    if crc16_ccitt_false(raw[1:payload_end]) != expected_crc:
        raise ValueError("bad CRC")
    return {
        "op_group": raw[1],
        "op_code": raw[2],
        "message_id": struct.unpack_from("<H", raw, 3)[0],
        "reserved": raw[5:7],
        "payload": raw[9:payload_end],
    }


def make_reserved(group: int, instance: int = 0) -> bytes:
    """protocol_details.frame.reserved, with normal byte 1 flags left clear."""
    if not 0 <= group <= 63 or not 0 <= instance <= 3:
        raise ValueError("group or instance out of range")
    return bytes([(instance & 0x03) | (group << 2), 0])


def transmit_fragments(frame: bytes, fragment_size: int = 20) -> list[tuple[str, bytes]]:
    """protocol_details.gatt_fragmentation.send_steps."""
    if fragment_size < 1:
        raise ValueError("fragment size must be positive")
    chunks = [frame[offset : offset + fragment_size] for offset in range(0, len(frame), fragment_size)]
    return [
        (TX_FINAL if index == len(chunks) - 1 else TX_DATA, chunk)
        for index, chunk in enumerate(chunks)
    ]


def wrap_relay_request(target: bytes, token: int, inner_frame: bytes) -> bytes:
    """protocol_details.thread_coap_relay.request payload layout."""
    if len(target) != 16:
        raise ValueError("target must be one IPv6 address")
    return target[::-1] + struct.pack("<ihhB", token, 1, len(inner_frame), 0) + inner_frame


class FsciStatusError(ValueError):
    """A nonzero FSCI status; trailing bytes are never decoded as values."""

    def __init__(self, status: int):
        self.status = status
        super().__init__(f"FSCI status {status}")


def read_uint_le(data: bytes, offset: int, width: int) -> tuple[int, int]:
    if width not in (1, 2) or offset + width > len(data):
        raise ValueError("truncated integer field")
    return int.from_bytes(data[offset : offset + width], "little"), offset + width


def decode_get_response(data: bytes, *, wide: bool) -> list[dict]:
    """Strict attribute_codec.get response decoder, including status byte."""
    if not data:
        raise ValueError("empty Get response")
    if data[0] != 0:
        raise FsciStatusError(data[0])
    width = 2 if wide else 1
    blocks = []
    offset = 1
    while offset < len(data):
        if offset + 2 + 3 * width > len(data):
            raise ValueError("truncated Get block header")
        attribute_id = struct.unpack_from("<H", data, offset)[0]
        offset += 2
        index, offset = read_uint_le(data, offset, width)
        count, offset = read_uint_le(data, offset, width)
        element_length, offset = read_uint_le(data, offset, width)
        value_bytes = count * element_length
        if value_bytes > len(data) - offset:
            raise ValueError("Get count/length exceeds remaining payload")
        values = [
            data[offset + position * element_length : offset + (position + 1) * element_length]
            for position in range(count)
        ]
        offset += value_bytes
        blocks.append(
            {
                "attribute_id": attribute_id,
                "index": index,
                "count": count,
                "element_length": element_length,
                "values": values,
            }
        )
    return blocks


def decode_capability_response(data: bytes, *, wide: bool) -> list[dict]:
    """Strict attribute_codec.capability_enumeration response decoder."""
    if not data:
        raise ValueError("empty capability response")
    if data[0] != 0:
        raise FsciStatusError(data[0])
    width = 2 if wide else 1
    entries = []
    offset = 1
    while offset < len(data):
        if offset + 2 + width > len(data):
            raise ValueError("truncated capability entry header")
        attribute_id = struct.unpack_from("<H", data, offset)[0]
        offset += 2
        count, offset = read_uint_le(data, offset, width)
        index_bytes = count * width
        if index_bytes > len(data) - offset:
            raise ValueError("capability count exceeds remaining payload")
        indexes = [
            int.from_bytes(data[offset + position * width : offset + (position + 1) * width], "little")
            for position in range(count)
        ]
        offset += index_bytes
        entries.append({"attribute_id": attribute_id, "indexes": indexes})
    return entries


def derive_tank_group(raw: bytes | None) -> int:
    """Fail-closed frame.reserved.tank_group_derivation."""
    if raw is None or len(raw) != 8:
        raise ValueError("GroupBitmap must be exactly eight bytes")
    group_mask = int.from_bytes(raw, "little")
    eligible = (group_mask >> 1) & ((1 << 30) - 1)
    if eligible == 0:
        raise ValueError("GroupBitmap has no eligible tank-group bit")
    return (eligible & -eligible).bit_length() + 1


def decode_thread_peers(prefix: bytes, entries: list[bytes]) -> list[dict]:
    """attribute_codec.peer_decoding, before any address construction."""
    if len(prefix) != 8:
        raise ValueError("mesh-local prefix must be exactly eight bytes")
    peers = []
    seen_serials = set()
    for entry in entries:
        if len(entry) != 28 or entry == bytes(28):
            continue
        serial_bytes = entry[14:28].rstrip(b"\x00")
        try:
            serial = serial_bytes.decode("ascii")
        except UnicodeDecodeError:
            continue
        if (
            not serial
            or serial == "00000000000000"
            or any(not 0x20 <= ord(character) < 0x7F for character in serial)
            or serial in seen_serials
        ):
            continue
        seen_serials.add(serial)
        peers.append(
            {
                "serial": serial,
                "model": struct.unpack_from("<H", entry, 12)[0],
                "age_ms": struct.unpack_from("<I", entry, 8)[0],
                "address": prefix + entry[:8],
            }
        )
    return peers


def parse_relay_response(data: bytes) -> dict:
    """Strict thread_coap_relay.response, including empty CoAP errors."""
    if len(data) < 25:
        raise ValueError("truncated CoAP response header")
    inner_length = struct.unpack_from("<h", data, 22)[0]
    if inner_length < 0 or len(data) != 25 + inner_length:
        raise ValueError("signed inner length does not match response payload")
    response_code = struct.unpack_from("<h", data, 20)[0]
    token = struct.unpack_from("<i", data, 16)[0]
    inner = data[25:]
    if response_code >= 400 and inner_length == 0:
        return {
            "response_code": response_code,
            "token": token,
            "inner_length": 0,
            "inner_frame": None,
            "error": True,
        }
    if not inner:
        raise ValueError("successful CoAP response requires an inner frame")
    inner_frame = parse_frame(inner)
    if not inner_frame["payload"]:
        raise ValueError("inner response has no FSCI status")
    if inner_frame["payload"][0] != 0:
        raise FsciStatusError(inner_frame["payload"][0])
    return {
        "response_code": response_code,
        "token": token,
        "inner_length": inner_length,
        "inner_frame": inner,
        "parsed_inner": inner_frame,
        "error": False,
    }


def parse_ecotech_advertisement(company_id: int | None, payload: bytes, details: dict) -> dict:
    """Company-gated exact current advertisement parser; never name/service based."""
    advertisement = details["advertisement"]
    if company_id != advertisement["company_id"]:
        raise ValueError("not the EcoTech company ID")
    if len(payload) != advertisement["payload_length"]:
        raise ValueError("wrong EcoTech advertisement length")
    model = struct.unpack_from("<H", payload, 0)[0]
    accepted_models = {entry["id"] for entry in advertisement["accepted_model_ids"]}
    if model not in accepted_models:
        raise ValueError("unknown EcoTech model")
    return {
        "model": model,
        "device_specific": struct.unpack_from("<I", payload, 3)[0],
        "pan_id": struct.unpack_from("<H", payload, 7)[0],
        "serial": payload[9:23].decode("ascii"),
    }


def generic_consumer_bytes(command: dict) -> bytes:
    """The current generic boundary: only value/template can emit bytes."""
    if "value" in command:
        return bytes(command["value"])
    if "template" in command:
        return bytes(item for item in command["template"] if isinstance(item, int))
    raise LookupError("documentary command has no generic executable byte sequence")


def test_crc_known_answer_and_storage_order(vectors):
    vector = vectors["crc_ccitt_false"]
    crc = crc16_ccitt_false(vector["input_ascii"].encode("ascii"))
    assert crc == vector["expected_crc"] == 0x29B1
    assert struct.pack("<H", crc) == bytes.fromhex(vector["expected_stored_le_hex"])
    assert crc16_ccitt_false(b"") == 0xFFFF


def test_exact_get_model_frame(vectors):
    vector = vectors["get_model"]
    payload = encode_get_attribute(vector["attribute_id"], vector["index"], vector["count"])
    assert payload == bytes.fromhex(vector["expected_payload_hex"])
    frame = build_frame(
        vector["op_group"],
        vector["op_code"],
        vector["message_id"],
        bytes.fromhex(vector["reserved_hex"]),
        payload,
    )
    assert frame == bytes.fromhex(vector["expected_frame_hex"])
    parsed = parse_frame(frame)
    assert parsed["op_group"] == 0xDE
    assert parsed["op_code"] == 0x17
    assert parsed["message_id"] == 2
    assert parsed["payload"] == payload


def test_exact_sanitized_captured_set_scene_frame(vectors):
    vector = vectors["captured_set_scene"]
    value = struct.pack("<HH", vector["scene_id"], vector["duration_seconds"])
    payload = encode_set_attribute(vector["attribute_id"], [value], vector["index"])
    assert payload == bytes.fromhex(vector["expected_payload_hex"])
    reserved = make_reserved(vector["group"])
    assert reserved == bytes.fromhex(vector["reserved_hex"])
    frame = build_frame(
        vector["op_group"],
        vector["op_code"],
        vector["message_id"],
        reserved,
        payload,
    )
    assert frame == bytes.fromhex(vector["expected_frame_hex"])
    parsed = parse_frame(frame)
    assert parsed["message_id"] == 12
    assert parsed["reserved"] == b"\x08\x00"
    assert parsed["payload"] == bytes.fromhex("91 01 00 01 04 01 00 00 00")
    assert "capture" in vector["provenance"].lower()
    assert "no serial" in vector["provenance"].lower()


def test_frame_parser_rejects_malformed_magic_length_crc_and_trailing_data(vectors):
    frame = bytes.fromhex(vectors["get_model"]["expected_frame_hex"])
    mutations = []
    mutations.append(bytes([0x03]) + frame[1:])
    mutations.append(frame[:7] + b"\x05\x00" + frame[9:])
    mutations.append(frame[:-1] + bytes([frame[-1] ^ 0x01]))
    mutations.append(frame[:-1])
    mutations.append(frame + b"\x00")
    for mutation in mutations:
        with pytest.raises(ValueError):
            parse_frame(mutation)


def test_twenty_byte_fragmentation_and_single_final_write(details, vectors):
    outer = bytes.fromhex(details["thread_coap_relay"]["synthetic_vector"]["expected_outer_frame_hex"])
    fragments = transmit_fragments(outer)
    assert [len(chunk) for _, chunk in fragments] == [20, 20, 11]
    assert [uuid for uuid, _ in fragments] == [TX_DATA, TX_DATA, TX_FINAL]
    assert b"".join(chunk for _, chunk in fragments) == outer

    get_model = bytes.fromhex(vectors["get_model"]["expected_frame_hex"])
    assert transmit_fragments(get_model) == [(TX_FINAL, get_model)]
    assert RX_DATA != TX_DATA and RX_FINAL != TX_FINAL


def test_attribute_codec_widths_padding_and_bounds():
    assert encode_get_attribute(4) == bytes.fromhex("04 00 00 01")
    assert encode_get_attribute(0x1234, 0x0201, 0x0302, wide=True) == bytes.fromhex(
        "34 12 01 02 02 03"
    )
    assert encode_get_attribute(4, 0, 0xFFFF) == bytes.fromhex("04 00 00 ff")
    with pytest.raises(ValueError):
        encode_get_attribute(4, 256, 1)

    padded = encode_set_attribute(104, [b"\x03", b"\x01\x00"])
    assert padded == bytes.fromhex("68 00 00 02 02 03 00 01 00")
    with pytest.raises(ValueError):
        encode_set_attribute(401, [b"\x00" * 256])


def test_synthetic_coap_relay_vector_and_outer_crc(details):
    vector = details["thread_coap_relay"]["synthetic_vector"]
    target = ipaddress.IPv6Address(vector["target_ipv6"]).packed
    inner = bytes.fromhex(vector["inner_frame_hex"])
    payload = wrap_relay_request(target, vector["token"], inner)
    assert payload == bytes.fromhex(vector["expected_payload_hex"])
    assert payload[:16] == target[::-1]
    assert struct.unpack_from("<i", payload, 16)[0] == vector["token"]
    assert struct.unpack_from("<h", payload, 20)[0] == 1
    assert struct.unpack_from("<h", payload, 22)[0] == len(inner)
    assert payload[24] == 0
    assert payload[25:] == inner

    outer = build_frame(0xDE, 0x19, vector["outer_message_id"], b"\x00\x00", payload)
    assert outer == bytes.fromhex(vector["expected_outer_frame_hex"])
    parsed = parse_frame(outer)
    assert parsed["payload"] == payload
    response_layout = details["thread_coap_relay"]["response"]["payload_layout"]
    assert response_layout[0]["order"] == "wire order; NOT reversed"
    assert details["thread_coap_relay"]["response"]["correlation"].startswith("Match token")


def test_generic_consumer_cannot_emit_documentary_commands(spec, commands):
    assert spec["device"]["integration"] == "identify_only"
    assert "protocol_handler" not in spec
    assert "entities" not in spec
    assert set(commands) == {
        "get_model",
        "start_scene",
        "all_off",
        "cancel_scene_resume_schedule",
        "set_clock",
        "restart_tank",
    }
    for name, command in commands.items():
        assert "value" not in command, name
        assert "template" not in command, name
        assert "locate" not in command, name
        with pytest.raises(LookupError, match="documentary command"):
            generic_consumer_bytes(command)


def test_every_tank_write_is_bounded_and_only_all_off_is_advanced(details, commands):
    write_names = {
        "start_scene",
        "all_off",
        "cancel_scene_resume_schedule",
        "set_clock",
        "restart_tank",
    }
    for name in write_names:
        command = commands[name]
        assert bool(command.get("advanced")) is (name == "all_off"), name
        assert (command.get("advanced_reason") or command["notes"]).strip(), name
        assert command["verification"] == "reported", name
        assert command["command_id"] == 0x18, name
    assert commands["get_model"].get("advanced", False) is False
    operations = details["logical_group_operations"]
    assert operations["all_off"]["attribute_id"] == 401
    assert operations["all_off"]["element_hex"] == "03 00 00 00"
    assert operations["set_clock"]["attribute_id"] == 201
    assert operations["set_clock"]["group"] == 1
    assert operations["restart_tank"]["attribute_id"] == 6
    assert operations["restart_tank"]["element_hex"] == "00"
    assert commands["start_scene"]["parameters"]["duration_seconds"]["max"] == 65535
    assert commands["set_clock"]["parameters"]["epoch"]["type"] == "uint32"

    limitations = details["consumer_limitations"]
    assert limitations["generic_commands"] is False
    assert limitations["generic_entities"] is False
    assert limitations["generic_light_controls"] is False
    assert limitations["discovery_writes"] is False
    assert limitations["automatic_actuation"] is False
    assert limitations["unattended_locate"] is False


def test_unknown_layouts_and_prefix_only_firmware_stay_out_of_control_surface(details, spec, commands):
    attribute_ids = {entry["id"] for entry in details["attribute_codec"]["attributes"]}
    assert 101 not in attribute_ids  # PhysicalValues
    assert 901 not in attribute_ids  # SupportedColorChannels
    assert 1500 not in attribute_ids  # Intensity
    assert "entities" not in spec
    assert not any("firmware" in name or "dfu" in name for name in commands)

    dfu = spec["features"][0]["dfu"]
    assert dfu["verification"] == "reported"
    assert dfu["enter"]["how"] == "unknown"
    assert "services" not in dfu
    assert "command" not in dfu["enter"]
    assert dfu["recovery"]["interrupted"] == "unknown"



def test_sanitized_ecotech_advertisement_positive_and_other_vendor_negative(details, spec):
    vector = details["advertisement"]["synthetic_vector"]
    payload = bytes.fromhex(vector["payload_hex"])
    parsed = parse_ecotech_advertisement(vector["company_id"], payload, details)
    assert parsed == vector["expected"]
    assert parsed["serial"] == "TESTSERIAL0001"
    for wrong_company in (0x0001, 0xFFFF, None):
        with pytest.raises(ValueError, match="company ID"):
            parse_ecotech_advertisement(wrong_company, payload, details)
    with pytest.raises(ValueError, match="length"):
        parse_ecotech_advertisement(vector["company_id"], payload[:-1], details)

    identity = spec["device"]["identification"]
    assert "local_names" not in identity
    assert "service_uuids" not in identity
    # 0x0202 is Rigado LLC's SIG assignment (the BLE module vendor), so a
    # company-ID-only matcher would claim any Rigado-based product.
    assert "manufacturer_data" not in identity
    for method in spec["device"]["discovery"]["methods"]:
        assert "local_name" not in method["ble"]
        assert "service_uuids" not in method["ble"]
        assert method["ble"]["manufacturer_data"]["company_id"] == 0x0202
        assert method["ble"]["manufacturer_data"]["pattern"]


def _discovery_selects(spec: dict, company_id: int | None, payload: bytes) -> bool:
    """A stdlib transcription of the prefix manufacturer-data matcher."""
    for method in spec["device"]["discovery"]["methods"]:
        matcher = method["ble"]["manufacturer_data"]
        if company_id != matcher["company_id"]:
            continue
        assert matcher.get("match", "prefix") == "prefix"
        if payload.startswith(bytes.fromhex(matcher["pattern"])):
            return True
    return False


def test_discovery_patterns_are_the_accepted_model_ids(details, spec):
    expected = {
        struct.pack("<H", entry["id"]).hex()
        for entry in details["advertisement"]["accepted_model_ids"]
    }
    patterns = {
        method["ble"]["manufacturer_data"]["pattern"]
        for method in spec["device"]["discovery"]["methods"]
    }
    assert patterns == expected == {"b300", "b400", "c300", "c400", "2a00", "9500"}


def test_rigado_company_id_with_foreign_payload_does_not_select(details, spec):
    vector = details["advertisement"]["synthetic_vector"]
    payload = bytes.fromhex(vector["payload_hex"])
    assert _discovery_selects(spec, 0x0202, payload)
    # Another product on a Rigado module: same company ID, unrelated payload.
    foreign = bytes.fromhex("0102030405060708")
    assert not _discovery_selects(spec, 0x0202, foreign)
    assert not _discovery_selects(spec, 0x0202, b"")
    assert not _discovery_selects(spec, 0x0001, payload)


def test_get_response_vectors_narrow_and_wide(details):
    response_vectors = details["attribute_codec"]["response_vectors"]
    for name in ("get_narrow_multiblock", "get_wide_multiblock"):
        vector = response_vectors[name]
        decoded = decode_get_response(bytes.fromhex(vector["payload_hex"]), wide=vector["wide"])
        assert len(decoded) == len(vector["expected"])
        for block, expected in zip(decoded, vector["expected"], strict=True):
            assert block["attribute_id"] == expected["attribute_id"]
            assert block["index"] == expected["index"]
            assert block["count"] == expected["count"]
            assert block["element_length"] == expected["element_length"]
            assert block["values"] == [bytes.fromhex(value) for value in expected["values_hex"]]
    assert decoded[-1]["values"] == [b"\xb3\x00"]


def test_get_response_rejects_truncation_overflow_trailing_and_nonzero_status(details):
    response_vectors = details["attribute_codec"]["response_vectors"]
    for name in ("get_narrow_multiblock", "get_wide_multiblock"):
        vector = response_vectors[name]
        raw = bytes.fromhex(vector["payload_hex"])
        with pytest.raises(ValueError):
            decode_get_response(b"", wide=vector["wide"])
        with pytest.raises(ValueError):
            decode_get_response(raw[:-1], wide=vector["wide"])
        with pytest.raises(ValueError):
            decode_get_response(raw + b"\x00", wide=vector["wide"])
        with pytest.raises(FsciStatusError) as failure:
            decode_get_response(b"\x07" + raw[1:], wide=vector["wide"])
        assert failure.value.status == 7

    with pytest.raises(ValueError, match="header"):
        decode_get_response(bytes.fromhex("00 01 00"), wide=False)
    with pytest.raises(ValueError, match="header"):
        decode_get_response(bytes.fromhex("00 01 00 03 00 02"), wide=True)
    with pytest.raises(ValueError, match="exceeds"):
        decode_get_response(bytes.fromhex("00 04 00 00 02 02 b3 00"), wide=False)
    with pytest.raises(ValueError, match="exceeds"):
        decode_get_response(bytes.fromhex("00 04 00 00 00 02 00 02 00 b3 00"), wide=True)


def test_capability_response_vectors_both_widths(details):
    response_vectors = details["attribute_codec"]["response_vectors"]
    for name in ("capability_wide", "capability_narrow"):
        vector = response_vectors[name]
        decoded = decode_capability_response(
            bytes.fromhex(vector["payload_hex"]), wide=vector["wide"]
        )
        assert decoded == vector["expected"]


def test_capability_response_rejects_bad_bounds_trailing_and_nonzero_status(details):
    response_vectors = details["attribute_codec"]["response_vectors"]
    for name in ("capability_wide", "capability_narrow"):
        vector = response_vectors[name]
        raw = bytes.fromhex(vector["payload_hex"])
        with pytest.raises(ValueError):
            decode_capability_response(b"", wide=vector["wide"])
        with pytest.raises(ValueError):
            decode_capability_response(raw[:-1], wide=vector["wide"])
        with pytest.raises(ValueError):
            decode_capability_response(raw + b"\x00", wide=vector["wide"])
        with pytest.raises(FsciStatusError) as failure:
            decode_capability_response(b"\xff" + raw[1:], wide=vector["wide"])
        assert failure.value.status == 255

    with pytest.raises(ValueError, match="header"):
        decode_capability_response(bytes.fromhex("00 04 00"), wide=False)
    with pytest.raises(ValueError, match="header"):
        decode_capability_response(bytes.fromhex("00 04 00 02"), wide=True)
    with pytest.raises(ValueError, match="exceeds"):
        decode_capability_response(bytes.fromhex("00 04 00 02 00"), wide=False)
    with pytest.raises(ValueError, match="exceeds"):
        decode_capability_response(bytes.fromhex("00 04 00 02 00 00 00"), wide=True)


def test_group_bitmap_derivation_is_fail_closed():
    assert derive_tank_group(bytes.fromhex("03 00 00 00 00 00 00 00")) == 2
    assert derive_tank_group(bytes.fromhex("04 00 00 00 00 00 00 00")) == 3
    assert derive_tank_group((1 << 30).to_bytes(8, "little")) == 31
    assert derive_tank_group(((1 << 40) | (1 << 1)).to_bytes(8, "little")) == 2
    for invalid in (
        None,
        b"",
        bytes(7),
        bytes(9),
        bytes(8),
        (1).to_bytes(8, "little"),
        (1 << 31).to_bytes(8, "little"),
        (1 << 40).to_bytes(8, "little"),
    ):
        with pytest.raises(ValueError):
            derive_tank_group(invalid)


def run_capability_exchange(responses: list[bytes | Exception], calls: list[int]):
    """Exercise only the documented 0x20 -> 0x25 EntryNotFound fallback."""
    def send(opcode: int) -> bytes:
        calls.append(opcode)
        response = responses[len(calls) - 1]
        if isinstance(response, Exception):
            raise response
        return response

    response = parse_frame(send(0x20))
    assert response["op_group"] == 0xDF and response["op_code"] == 0x20
    try:
        return decode_capability_response(response["payload"], wide=True)
    except FsciStatusError as error:
        if error.status != 255:
            raise

    response = parse_frame(send(0x25))
    assert response["op_group"] == 0xDF and response["op_code"] == 0x25
    return decode_capability_response(response["payload"], wide=False)


def test_capability_exchange_retries_only_entry_not_found(details):
    def response(opcode: int, message_id: int, payload: bytes) -> bytes:
        return build_frame(0xDF, opcode, message_id, b"\x00\x00", payload)

    entry_not_found = response(0x20, 1, b"\xff")
    narrow_success = response(
        0x25,
        2,
        bytes.fromhex(
            details["attribute_codec"]["response_vectors"]["capability_narrow"]["payload_hex"]
        ),
    )
    calls = []
    decoded = run_capability_exchange([entry_not_found, narrow_success], calls)
    assert calls == [0x20, 0x25]
    assert decoded == details["attribute_codec"]["response_vectors"]["capability_narrow"]["expected"]

    calls = []
    with pytest.raises(FsciStatusError) as fallback_failure:
        run_capability_exchange([entry_not_found, response(0x25, 2, b"\x07")], calls)
    assert fallback_failure.value.status == 7
    assert calls == [0x20, 0x25]

    calls = []
    with pytest.raises(FsciStatusError) as unsupported:
        run_capability_exchange([response(0x20, 1, b"\x07")], calls)
    assert unsupported.value.status == 7
    assert calls == [0x20]

    calls = []
    with pytest.raises(TimeoutError):
        run_capability_exchange([TimeoutError("no response")], calls)
    assert calls == [0x20]

    bad_crc = bytearray(entry_not_found)
    bad_crc[-1] ^= 0x01
    calls = []
    with pytest.raises(ValueError, match="CRC"):
        run_capability_exchange([bytes(bad_crc)], calls)
    assert calls == [0x20]

    calls = []
    with pytest.raises(ValueError, match="header"):
        run_capability_exchange([response(0x20, 1, bytes.fromhex("00 04 00"))], calls)
    assert calls == [0x20]


def test_thread_peer_filter_rejects_zero_serial_and_malformed_entries(details):
    vector = details["attribute_codec"]["peer_decoding"]["synthetic_vector"]
    prefix = bytes.fromhex(vector["prefix_hex"])
    valid = bytes.fromhex(vector["valid_entry_hex"])
    zero_serial = bytes.fromhex(vector["zero_serial_entry_hex"])
    assert zero_serial != bytes(28)
    assert zero_serial[8:14] != bytes(6)
    assert zero_serial[14:28] == b"00000000000000"

    embedded_nul = bytearray(valid)
    embedded_nul[18] = 0
    negative_entries = {
        "zero serial sentinel with nonzero metadata": zero_serial,
        "all-zero entry": bytes(28),
        "short entry": valid[:-1],
        "overlong entry": valid + b"\x00",
        "control-character serial": valid[:14] + b"\x01" + valid[15:],
        "high-byte non-ASCII serial": valid[:14] + b"\x80" + valid[15:],
        "embedded NUL serial": bytes(embedded_nul),
        "all-NUL serial with nonzero metadata": zero_serial[:14] + bytes(14),
    }
    for name, entry in negative_entries.items():
        assert decode_thread_peers(prefix, [entry]) == [], name

    peers = decode_thread_peers(prefix, [*negative_entries.values(), valid, valid])
    assert peers == [
        {
            "serial": vector["expected"]["serial"],
            "model": vector["expected"]["model"],
            "age_ms": vector["expected"]["age_ms"],
            "address": bytes.fromhex(vector["expected"]["address_hex"]),
        }
    ], "only the first instance of the valid duplicate serial survives"
    with pytest.raises(ValueError, match="prefix"):
        decode_thread_peers(prefix[:-1], [valid])
    with pytest.raises(ValueError, match="prefix"):
        decode_thread_peers(prefix + b"\x00", [valid])


def test_relay_content_and_empty_proxy_error_vectors(details):
    response_vectors = details["thread_coap_relay"]["response"]["response_vectors"]
    content = response_vectors["content"]
    decoded = parse_relay_response(bytes.fromhex(content["payload_hex"]))
    assert decoded["response_code"] == content["expected"]["response_code"] == 205
    assert decoded["token"] == content["expected"]["token"]
    assert decoded["inner_length"] == content["expected"]["inner_length"]
    assert decoded["inner_frame"].hex(" ") == content["expected"]["inner_frame_hex"]
    nested = decode_get_response(decoded["parsed_inner"]["payload"], wide=False)
    assert nested[-1]["values"] == [b"\xb3\x00"]

    error_vector = response_vectors["proxying_not_supported_empty"]
    error = parse_relay_response(bytes.fromhex(error_vector["payload_hex"]))
    assert error["response_code"] == error_vector["expected"]["response_code"] == 512
    assert error["response_code"] != 505
    assert error["token"] == error_vector["expected"]["token"]
    assert error["inner_length"] == 0
    assert error["inner_frame"] is None
    assert error["error"] is True


def test_relay_response_rejects_signed_length_errors_empty_success_and_bad_inner(details):
    content = details["thread_coap_relay"]["response"]["response_vectors"]["content"]
    raw = bytes.fromhex(content["payload_hex"])
    negative_length = raw[:22] + struct.pack("<h", -1) + raw[24:]
    with pytest.raises(ValueError, match="signed inner length"):
        parse_relay_response(negative_length)
    with pytest.raises(ValueError, match="signed inner length"):
        parse_relay_response(raw[:-1])
    with pytest.raises(ValueError, match="signed inner length"):
        parse_relay_response(raw + b"\x00")
    with pytest.raises(ValueError, match="header"):
        parse_relay_response(raw[:24])

    empty_success = raw[:20] + struct.pack("<h", 205) + struct.pack("<h", 0) + raw[24:25]
    with pytest.raises(ValueError, match="requires an inner frame"):
        parse_relay_response(empty_success)
    invalid_error_inner = raw[:20] + struct.pack("<h", 400) + struct.pack("<h", 1) + raw[24:25] + b"\x00"
    with pytest.raises(ValueError):
        parse_relay_response(invalid_error_inner)


def test_relay_retry_reuses_coap_payload_and_token_with_fresh_outer_id(details):
    vector = details["thread_coap_relay"]["synthetic_vector"]
    payload = bytes.fromhex(vector["expected_payload_hex"])
    first = build_frame(0xDE, 0x19, vector["outer_message_id"], b"\x00\x00", payload)
    retry = vector["retry"]
    second = build_frame(0xDE, 0x19, retry["outer_message_id"], b"\x00\x00", payload)
    assert first == bytes.fromhex(vector["expected_outer_frame_hex"])
    assert second == bytes.fromhex(retry["expected_outer_frame_hex"])
    assert first != second
    parsed_first = parse_frame(first)
    parsed_second = parse_frame(second)
    assert parsed_first["message_id"] == 9
    assert parsed_second["message_id"] == 10
    assert parsed_first["payload"] == parsed_second["payload"] == payload
    assert struct.unpack_from("<i", parsed_first["payload"], 16)[0] == vector["token"]
    assert struct.unpack_from("<i", parsed_second["payload"], 16)[0] == vector["token"]
    assert retry["same_coap_payload_and_token"] is True
