"""Offline proof that the LOOI L-01 spec is implementable on its own.

Protocol transcriptions below use only the Python standard library. PyYAML is
used solely to read the published spec/vectors, and pytest only as the test
runner. No vendor or project client code is imported, and no hardware is used.
"""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "looi-robot-l01.yaml"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def bytes_from_hex(value: str) -> bytes:
    return bytes.fromhex(value)


def crc16(data: bytes) -> int:
    """Transcription of protocol_details.ota.crc16."""
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            else:
                crc = (crc << 1) & 0xFFFF
    return crc


def encode_movement(forward: float, veer: float) -> bytes:
    """Transcription of protocol_details.movement.normalized_encoding."""
    if not -1.0 <= forward <= 1.0 or not -1.0 <= veer <= 1.0:
        raise ValueError("normalized movement components must be in -1..1")
    return struct.pack("bb", int(forward * 127), int(veer * 127))


def parse_power(data: bytes) -> dict[str, int | bool]:
    """Two-byte direct FED8 power read."""
    if len(data) != 2:
        raise ValueError("power read must contain exactly two bytes")
    return {"battery_percent": data[0], "external_power": data[1] == 1}


def parse_cliff(data: bytes, *, telemetry: bool = False) -> dict[str, bool]:
    """Four active-low bytes, with the optional telemetry type-01 header."""
    expected_length = 5 if telemetry else 4
    if len(data) != expected_length:
        raise ValueError("cliff packet has the wrong length")
    if telemetry and data[0] != 1:
        raise ValueError("not a type-01 telemetry packet")
    values = data[1:] if telemetry else data
    names = ("front_left", "front_right", "back_left", "back_right")
    return {name: value == 0 for name, value in zip(names, values, strict=True)}


def parse_official_telemetry(data: bytes) -> dict:
    """Fixed mappings in protocol_details.telemetry.official_2_10_0."""
    if not data:
        raise ValueError("empty telemetry packet")
    packet_type = data[0]
    fixed_lengths = {
        0x01: 5,
        0x02: 3,
        0x05: 1,
        0x06: 1,
        0x07: 2,
        0x08: 2,
        0x09: 2,
        0x0A: 2,
        0x0B: 2,
        0x12: 3,
    }
    if packet_type == 0x0E:
        if len(data) < 2:
            raise ValueError("type 0E needs at least one payload byte")
        return {"type": "raw_tof_field", "raw": data[1:]}
    if packet_type not in fixed_lengths:
        return {"type": "unknown", "raw": data}
    if len(data) != fixed_lengths[packet_type]:
        raise ValueError("fixed telemetry packet has the wrong length")
    if packet_type == 0x01:
        return {"type": "cliff_contact", **parse_cliff(data, telemetry=True)}
    if packet_type == 0x02:
        return {
            "type": "evade_raw",
            "evade_left_raw": data[1],
            "evade_right_raw": data[2],
        }
    if packet_type in (0x05, 0x06):
        return {"type": "phone_attached" if packet_type == 0x05 else "phone_removed"}
    if packet_type == 0x07:
        return {"type": "sequence_complete", "sequence_number": data[1]}
    if packet_type == 0x08:
        return {"type": "battery_percent", "battery_percent": data[1]}
    if packet_type in (0x09, 0x0A):
        return {
            "type": "left_touch" if packet_type == 0x09 else "right_touch",
            "pressed": data[1] == 1,
        }
    if packet_type == 0x0B:
        return {"type": "external_power", "external_power": data[1] == 1}
    if data[1] != 0 or data[2] not in (0, 1, 2):
        raise ValueError("unknown front-button event")
    return {
        "type": "front_button",
        "event": ("click", "double-click", "long-click")[data[2]],
    }


def fragment_sequence(records: bytes, sequence_number: int) -> list[bytes]:
    """Transcription of protocol_details.sequences.fragmentation."""
    if not records:
        raise ValueError("a sequence needs at least one complete record")
    fragments: list[bytes] = []
    current = bytearray((0, sequence_number & 0xFF))
    offset = 0
    while offset < len(records):
        if offset + 3 > len(records):
            raise ValueError("truncated record header")
        width = 6 if 5 <= records[offset + 2] <= 11 else 3
        if offset + width > len(records):
            raise ValueError("truncated record payload")
        record = records[offset : offset + width]
        if len(current) + width > 20:
            fragments.append(bytes(current))
            current = bytearray((len(fragments), sequence_number & 0xFF))
        current.extend(record)
        offset += width
    fragments.append(bytes(current))
    return fragments


def build_ota_command(command_id: int, payload: bytes = b"") -> bytes:
    """Transcription of protocol_details.ota.command_packets."""
    if not 0 <= command_id <= 0xFFFF or len(payload) > 16:
        raise ValueError("invalid OTA command ID or payload")
    packet = bytearray(20)
    struct.pack_into("<H", packet, 0, command_id)
    packet[2 : 2 + len(payload)] = payload
    struct.pack_into("<H", packet, 18, crc16(packet[:18]))
    return bytes(packet)


def parse_ota_command_ack(data: bytes) -> tuple[int, int]:
    """Validate a command ACK; returns acknowledged ID and status."""
    if len(data) != 20:
        raise ValueError("OTA command ACK must be 20 bytes")
    if struct.unpack_from("<H", data, 18)[0] != crc16(data[:18]):
        raise ValueError("bad OTA command CRC")
    if struct.unpack_from("<H", data, 0)[0] != 3:
        raise ValueError("not an OTA command ACK")
    return struct.unpack_from("<HH", data, 2)


def fragment_ota_sector(sector: bytes, sector_index: int) -> list[bytes]:
    """Packetize one actual-length sector and append its internal ACK marker."""
    if not 1 <= len(sector) <= 4096:
        raise ValueError("sector must contain 1..4096 bytes")
    queue: list[bytes] = []
    sector_crc = crc16(sector)
    fragment_index = 0
    data_offset = 0
    while data_offset < len(sector):
        chunk = sector[data_offset : data_offset + 460]
        data_offset += len(chunk)
        header = struct.pack("<H", sector_index)
        if data_offset == len(sector):
            packet = header + b"\xff" + chunk + struct.pack("<H", sector_crc)
        else:
            packet = header + bytes((fragment_index,)) + chunk
            fragment_index += 1
        queue.append(packet)
    queue.append(b"")
    return queue


def fragment_ota_image(image: bytes) -> list[bytes]:
    """Transcription of protocol_details.ota.sector_transfer."""
    queue: list[bytes] = []
    for sector_index, sector_offset in enumerate(range(0, len(image), 4096)):
        sector = image[sector_offset : sector_offset + 4096]
        queue.extend(fragment_ota_sector(sector, sector_index))
    return queue


def parse_ota_sector_ack(data: bytes, expected_index: int) -> dict[str, int]:
    """Validate sector ACK index/length/status; zero is the only success."""
    if len(data) < 4:
        raise ValueError("short sector ACK")
    sector_index, status = struct.unpack_from("<HH", data, 0)
    if sector_index != expected_index:
        raise ValueError("out-of-order sector ACK")
    if status not in (0, 1, 2, 3):
        raise ValueError("unknown sector ACK status")
    result = {"sector_index": sector_index, "status": status}
    if status == 2:
        if len(data) < 6:
            raise ValueError("short sector-index error ACK")
        result["device_expected_index"] = struct.unpack_from("<H", data, 4)[0]
    return result


def test_crc16_standard_check_value(spec):
    published = spec["protocol_details"]["ota"]["crc16"]
    assert crc16(published["check"]["ascii"].encode("ascii")) == 0x31C3
    assert published["check"]["value"] == "0x31c3"


@pytest.mark.parametrize(
    ("forward", "veer", "expected"),
    [
        (1.0, -1.0, "7f 81"),
        (-1.0, 1.0, "81 7f"),
        (0.5, -0.5, "3f c1"),
        (0.0, 0.0, "00 00"),
    ],
)
def test_movement_matches_published_vectors(spec, forward, veer, expected):
    assert encode_movement(forward, veer) == bytes_from_hex(expected)
    published = spec["protocol_details"]["movement"]["vectors"]
    assert any(
        vector["forward"] == forward
        and vector["veer"] == veer
        and vector["wire_hex"] == expected
        for vector in published
    )


def test_movement_rejects_wraparound():
    with pytest.raises(ValueError):
        encode_movement(1.01, 0)
    with pytest.raises(ValueError):
        encode_movement(0, -2)


def test_direct_power_and_battery_telemetry(spec):
    vector = spec["protocol_details"]["telemetry"]["direct_power_vector"]
    assert parse_power(bytes_from_hex(vector["wire_hex"])) == vector["decoded"]
    assert parse_official_telemetry(b"\x08\x4a") == {
        "type": "battery_percent",
        "battery_percent": 74,
    }
    assert parse_power(b"\x4a\x00")["external_power"] is False
    with pytest.raises(ValueError):
        parse_power(b"\x4a")


def test_active_low_cliff_reads_and_telemetry(spec):
    expected = {
        "front_left": True,
        "front_right": False,
        "back_left": False,
        "back_right": True,
    }
    direct = spec["protocol_details"]["telemetry"]["direct_cliff_vector"]
    assert parse_cliff(bytes_from_hex(direct["wire_hex"])) == expected
    assert parse_official_telemetry(bytes_from_hex("01 00 01 01 00")) == {
        "type": "cliff_contact",
        **expected,
    }
    assert parse_cliff(b"\x01\x01\x01\x01") == dict.fromkeys(expected, False)
    with pytest.raises(ValueError):
        parse_cliff(b"\x00\x01", telemetry=True)


def test_type_02_official_mapping_does_not_become_community_imu():
    assert parse_official_telemetry(bytes_from_hex("02 ff b2")) == {
        "type": "evade_raw",
        "evade_left_raw": 255,
        "evade_right_raw": 178,
    }


def test_raw_and_event_telemetry_boundaries():
    assert parse_official_telemetry(bytes_from_hex("0e 42 00")) == {
        "type": "raw_tof_field",
        "raw": b"\x42\x00",
    }
    assert parse_official_telemetry(bytes_from_hex("12 00 02"))["event"] == "long-click"
    assert parse_official_telemetry(b"\xff\x01")["type"] == "unknown"
    with pytest.raises(ValueError):
        parse_official_telemetry(b"\x08")


def test_exact_sanitized_fe00_vector(spec):
    vector = spec["protocol_details"]["sequences"]["exact_sanitized_vector"]
    fragments = fragment_sequence(
        bytes_from_hex(vector["records_hex"]), vector["sequence_number"]
    )
    assert fragments == [bytes_from_hex(value) for value in vector["fragments_hex"]]
    assert [len(fragment) for fragment in fragments] == vector["fragment_lengths"]
    assert fragments[0].hex() == "00000000010032030a0a010a32030f0a010f2a03"


def test_sequence_never_splits_a_six_byte_record():
    three_byte_records = b"".join(bytes((index, 0, 1)) for index in range(5))
    six_byte_record = bytes((9, 8, 5, 7, 6, 4))
    final_record = bytes((1, 2, 3))
    fragments = fragment_sequence(three_byte_records + six_byte_record + final_record, 0x2A)
    assert len(fragments[0]) == 17
    assert fragments[0] == b"\x00\x2a" + three_byte_records
    assert fragments[1] == b"\x01\x2a" + six_byte_record + final_record
    assert six_byte_record in fragments[1]


def test_sequence_rejects_truncated_records():
    with pytest.raises(ValueError):
        fragment_sequence(b"\x00\x00", 0)
    with pytest.raises(ValueError):
        fragment_sequence(b"\x00\x00\x05\x01", 0)


def test_ota_command_vectors_match_spec_and_advanced_end_command(spec):
    vectors = {
        vector["name"]: bytes_from_hex(vector["wire_hex"])
        for vector in spec["protocol_details"]["ota"]["command_packets"]["vectors"]
    }
    assert build_ota_command(1, struct.pack("<I", 4096)) == vectors["start_4096"]
    assert build_ota_command(2) == vectors["end"]
    ack = build_ota_command(3, struct.pack("<HH", 1, 0))
    assert ack == vectors["ack_start_accept"]
    assert parse_ota_command_ack(ack) == (1, 0)

    characteristics = spec["services"][2]["characteristics"]
    end_command = characteristics[2]["commands"]["end_ota"]
    assert end_command["advanced"] is True
    assert bytes(end_command["value"]) == vectors["end"]


def test_ota_command_ack_rejects_bad_crc_and_refusal():
    refused = build_ota_command(3, struct.pack("<HH", 1, 1))
    assert parse_ota_command_ack(refused) == (1, 1)
    corrupted = bytearray(build_ota_command(3, struct.pack("<HH", 1, 0)))
    corrupted[5] ^= 1
    with pytest.raises(ValueError):
        parse_ota_command_ack(corrupted)
    with pytest.raises(ValueError):
        parse_ota_command_ack(b"\x03\x00")


def test_exact_single_sector_ota_fragment(spec):
    vector = spec["protocol_details"]["ota"]["sector_transfer"]["exact_vector"]
    sector = bytes_from_hex(vector["sector_hex"])
    assert crc16(sector) == 0xF28A
    fragments = fragment_ota_sector(sector, 2)
    sector_packets = fragments[:-1]
    assert sector_packets == [bytes_from_hex(value) for value in vector["fragments_hex"]]
    assert fragments[-1] == b""


def test_ota_460_byte_fragmentation_and_final_crc(spec):
    vector = spec["protocol_details"]["ota"]["sector_transfer"]["multi_fragment_vector"]
    image = bytes(range(250)) * 4
    fragments = fragment_ota_image(image)
    packets, marker = fragments[:-1], fragments[-1]
    assert [len(packet) for packet in packets] == vector["fragment_lengths"]
    assert [len(packet) - (5 if index == 2 else 3) for index, packet in enumerate(packets)] == vector["fragment_data_lengths"]
    assert packets[0][:3].hex(" ") == vector["nonfinal_headers_hex"][0]
    assert packets[1][:3].hex(" ") == vector["nonfinal_headers_hex"][1]
    assert packets[2][:3].hex(" ") == vector["final_header_hex"]
    assert packets[2][-2:] == struct.pack("<H", 0x1E60)
    assert crc16(image) == 0x1E60
    assert marker == b"" and vector["wait_marker_after_final"] is True


def test_ota_sector_boundary_and_full_final_chunk():
    packets = fragment_ota_image(bytes(4097))
    assert len(packets) == 12
    assert packets[8][:3] == b"\x00\x00\xff"
    assert len(packets[8]) == 421
    assert packets[9] == b""
    assert packets[10][:3] == b"\x01\x00\xff"
    assert packets[11] == b""

    full_final_chunk = fragment_ota_image(bytes(460))
    assert len(full_final_chunk) == 2
    assert full_final_chunk[0][:3] == b"\x00\x00\xff"
    assert len(full_final_chunk[0]) == 465


def test_ota_sector_ack_status_rules():
    assert parse_ota_sector_ack(struct.pack("<HH", 0, 0), 0) == {
        "sector_index": 0,
        "status": 0,
    }
    for status in (1, 3):
        assert parse_ota_sector_ack(struct.pack("<HH", 0, status), 0)["status"] == status
    assert parse_ota_sector_ack(struct.pack("<HHH", 0, 2, 7), 0) == {
        "sector_index": 0,
        "status": 2,
        "device_expected_index": 7,
    }
    with pytest.raises(ValueError):
        parse_ota_sector_ack(struct.pack("<HH", 1, 0), 0)
    with pytest.raises(ValueError):
        parse_ota_sector_ack(struct.pack("<HH", 0, 99), 0)
    with pytest.raises(ValueError):
        parse_ota_sector_ack(struct.pack("<HH", 0, 2), 0)


def test_generic_consumer_cannot_render_unattended_motion_or_ota(spec):
    assert spec["device"]["integration"] == "identify_only"
    assert all("command_characteristic" not in entity for entity in spec["entities"])
    assert all(entity["platform"] != "button" for entity in spec["entities"])
    commands = {
        name: command
        for service in spec["services"]
        for characteristic in service.get("characteristics", [])
        for name, command in characteristic.get("commands", {}).items()
    }
    assert all("locate" not in command for command in commands.values())
    for name in (
        "set_movement",
        "set_head_angle",
        "set_head_angular_speed",
        "enable_wireless_charging",
    ):
        assert not commands[name].get("advanced")
        assert commands[name]["notes"]
    for name in (
        "upload_ota_image",
        "start_ota",
        "end_ota",
    ):
        assert commands[name]["advanced"] is True
        assert commands[name]["advanced_reason"]
    assert "locate" not in commands["stop_movement"]
    assert "locate" not in commands["stop_sequence"]


@pytest.mark.parametrize(
    ("name", "expected_value"),
    [
        ("stop_head_angular_speed", [0x00, 0x00]),
        ("disable_wireless_charging", [0x04]),
        ("stop_movement", [0x00, 0x00]),
        ("stop_sequence", [0x00, 0x00, 0x01, 0xFF, 0x00, 0x01]),
    ],
)
def test_attended_session_recovery_commands_are_immediately_accessible(
    spec, name, expected_value
):
    commands = {
        command_name: command
        for service in spec["services"]
        for characteristic in service.get("characteristics", [])
        for command_name, command in characteristic.get("commands", {}).items()
    }
    command = commands[name]
    assert command["value"] == expected_value
    assert command.get("advanced", False) is False
    assert "template" not in command
    assert not command.get("parameters")
    assert not command.get("advanced_reason")


def test_no_automatic_name_matcher_contradicts_discovery_none():
    spec = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
    device = spec["device"]
    assert device["discovery"]["none"]
    identification = device["identification"]
    for key in ("local_name_prefix", "local_name_prefixes", "local_names", "service_uuids", "manufacturer_data"):
        assert key not in identification, key
    assert "LOOI" in identification["notes"]
