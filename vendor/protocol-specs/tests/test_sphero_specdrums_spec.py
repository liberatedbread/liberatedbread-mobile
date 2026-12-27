"""Independent Specdrums R2-envelope and bounded BLE-MIDI vectors."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/sphero-specdrums.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
ESCAPES = {0xAB: (0xAB, 0x23), 0x8D: (0xAB, 0x05), 0xD8: (0xAB, 0x50)}


def build_untargeted(flags, did, cid, sequence, payload=b""):
    body = bytes((flags, did, cid, sequence)) + payload
    checksum = (~sum(body)) & 0xFF
    escaped = b"".join(
        bytes(ESCAPES.get(value, (value,))) for value in body + bytes((checksum,))
    )
    return bytes((0x8D,)) + escaped + bytes((0xD8,))


def test_public_r2_vectors_and_all_escape_mappings():
    vectors = DETAILS["r2_api_v2"]["public_untargeted_vectors"]
    for name in ("init", "off"):
        vector = vectors[name]
        fields = vector["fields"]
        built = build_untargeted(
            fields["flags"],
            fields["did"],
            fields["cid"],
            fields["sequence"],
            bytes.fromhex(fields["payload_hex"]),
        )
        assert built == bytes.fromhex(vector["hex"])
        assert built[-2] == fields["checksum"]

    escape = DETAILS["r2_api_v2"]["synthetic_escape_vector"]
    body = bytes.fromhex(escape["unescaped_body_hex"])
    assert build_untargeted(body[0], body[1], body[2], body[3]) == bytes.fromhex(
        escape["wire_hex"]
    )


def decode_channel_voice_packet(raw):
    if not raw or raw[0] & 0xC0 != 0x80:
        raise ValueError("invalid BLE-MIDI header")
    timestamp_high = raw[0] & 0x3F
    previous_low = None
    previous_timestamp = None
    running_status = None
    events = []
    offset = 1
    while offset < len(raw):
        if raw[offset] & 0x80:
            low = raw[offset] & 0x7F
            offset += 1
            if previous_low is not None and low < previous_low:
                timestamp_high += 1
            previous_low = low
            timestamp = (timestamp_high << 7) | low
        elif running_status is not None and previous_timestamp is not None:
            timestamp = previous_timestamp
        else:
            raise ValueError("missing timestamp")
        if offset >= len(raw):
            raise ValueError("truncated message")
        status = raw[offset]
        if status & 0x80:
            offset += 1
            if status >= 0xF8:
                events.append((status, (), timestamp))
                previous_timestamp = timestamp
                continue
            if not 0x80 <= status <= 0xEF:
                raise ValueError("unsupported message class")
            running_status = status
        else:
            if running_status is None:
                raise ValueError("orphan running status")
            status = running_status
        width = 1 if 0xC0 <= status <= 0xDF else 2
        data = raw[offset : offset + width]
        if len(data) != width or any(value & 0x80 for value in data):
            raise ValueError("invalid or truncated data")
        offset += width
        events.append((status, tuple(data), timestamp))
        previous_timestamp = timestamp
    return [
        {
            "status": status,
            "data_hex": " ".join(f"{value:02x}" for value in data),
            "timestamp_ms": timestamp,
            "delta_ms": timestamp - (events[index - 1][2] if index else timestamp),
        }
        for index, (status, data, timestamp) in enumerate(events)
    ]


def test_bounded_ble_midi_synthetic_vectors():
    vectors = DETAILS["ble_midi"]["synthetic_vectors"]
    for name in ("one_message", "running_status", "two_messages"):
        vector = vectors[name]
        assert decode_channel_voice_packet(bytes.fromhex(vector["hex"])) == vector["events"]


def test_bounded_ble_midi_rejects_malformed_or_unsupported_packets():
    for vector in DETAILS["ble_midi"]["synthetic_vectors"]["malformed"]:
        try:
            decode_channel_voice_packet(bytes.fromhex(vector["hex"]))
        except ValueError:
            pass
        else:
            raise AssertionError(f"accepted malformed vector: {vector}")


def test_custom_transport_has_no_unsafe_executable_commands():
    for service in SPEC["services"]:
        for characteristic in service.get("characteristics", []):
            assert "commands" not in characteristic
    boundary = DETAILS["r2_api_v2"]["targeted_specdrums_boundary"]
    assert boundary["target"] == 0x11
    assert boundary["source"] == 1
    assert "unresolved" in boundary
    assert SPEC["device"]["testing"]["status"] == "untested"
