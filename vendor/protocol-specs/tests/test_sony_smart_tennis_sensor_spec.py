"""Independent synthetic Sony SSE-TN1W Identify/ATCAP codec tests.

PyYAML only reads the published fixtures. Every encoder, decoder, stream and
field algorithm below is an independent standard-library transcription of the
spec; no project, vendor, audit, or hardware code is imported. No frame is a
capture and no real identifier or owner record is used.
"""

from __future__ import annotations

import datetime
import random
import struct
from pathlib import Path

import pytest
import yaml

SPEC_PATH = Path(__file__).resolve().parent.parent / "device-specs/devices/sony-smart-tennis-sensor.yaml"
ATCAP_HEADER = b"\xff\xff\xff\x00\x16"
IDENTIFY_HEADER = b"\xff\xff\xfd\x00\x01"
TRAILER = b"\xff\xff\xfe"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def vectors(spec) -> dict[str, dict]:
    entries = spec["protocol_details"]["test_vectors"]["entries"]
    assert len(entries) == 15
    result = {entry["name"]: entry for entry in entries}
    assert len(result) == len(entries)
    return result


def make_frame(opcode: int, payload: bytes = b"") -> bytes:
    assert 0 <= opcode <= 255 and len(payload) <= 255
    return ATCAP_HEADER + bytes((opcode, len(payload))) + payload + b"\x00" + TRAILER


def encode_native(decoded: bytes) -> bytes:
    """Transcribe the payload-only escape, including the N=255 look-behind bug."""
    assert decoded[:3] == b"\xff\xff\xff" and len(decoded) >= 11
    length = decoded[6]
    assert len(decoded) == 11 + length
    encoded = bytearray(decoded[:7])
    for value in decoded[7 : 7 + length]:
        encoded.append(value)
        if value == 0xFF and len(encoded) >= 2 and encoded[-2] == 0xFF:
            encoded.append(0)
    encoded.extend(decoded[7 + length :])
    return bytes(encoded)


def encode_supported(decoded: bytes) -> bytes:
    if decoded[6] == 255 and decoded[7] == 0xFF:
        raise ValueError("N=255 with leading ff does not round-trip in this protocol build")
    return encode_native(decoded)


def decode_native(encoded: bytes) -> bytes:
    """Transcribe first-two-position copying and exact ff ff 00 removal."""
    assert encoded[:3] == b"\xff\xff\xff" and len(encoded) >= 11
    span = len(encoded) - 11
    decoded = bytearray(encoded[:7])
    if span:
        decoded.append(encoded[7])
    if span >= 2:
        decoded.append(encoded[8])
    if span >= 3:
        for source in range(9, len(encoded) - 4):
            if encoded[source] == 0 and encoded[source - 1] == 0xFF and encoded[source - 2] == 0xFF:
                continue
            decoded.append(encoded[source])
    decoded.extend(encoded[-4:])
    return bytes(decoded)


def validate_atcap(decoded: bytes) -> None:
    if len(decoded) < 11 or decoded[:5] != ATCAP_HEADER:
        raise ValueError("bad ATCAP header/version")
    length = decoded[6]
    if len(decoded) != 11 + length:
        raise ValueError("unescaped payload length does not match decoded frame")
    if decoded[7 + length] != 0:
        raise ValueError("reserved byte is not zero")
    if decoded[-3:] != TRAILER:
        raise ValueError("bad ATCAP trailer")


def decode_supported(encoded: bytes) -> bytes:
    decoded = decode_native(encoded)
    validate_atcap(decoded)
    if encode_native(decoded) != encoded:
        raise ValueError("non-canonical or defective escaped frame")
    return decoded


def parse_identify(frame: bytes) -> None:
    if len(frame) != 20 or frame[:3] != IDENTIFY_HEADER[:3]:
        raise ValueError("bad Identify header or length")
    if frame[5] not in (0, 1, 2) or frame[-3:] != TRAILER:
        raise ValueError("bad Identify command or trailer")
    # Offset 16 is deliberately not checked: the recovered receiver ignores it.


def identify_compatible(frame: bytes) -> bool:
    parse_identify(frame)
    return frame[5] == 0 and frame[3] == 0 and frame[4] <= 1 and frame[6] == 0 and frame[7] < 0x17


def identify_ack(frame: bytes, ok_vector: bytes) -> bytes:
    parse_identify(ok_vector)
    if frame[5] != 0:
        raise ValueError("ACK answers only sensor command 0")
    if identify_compatible(frame):
        return ok_vector
    failed = bytearray(ok_vector)
    failed[6] = 2
    return bytes(failed)


def split_stream(chunks) -> tuple[list[tuple[str, bytes]], bytes]:
    """Resynchronize, split and decode across arbitrary RFCOMM read chunks."""
    buffer = bytearray()
    frames: list[tuple[str, bytes]] = []
    markers = (b"\xff\xff\xfd", b"\xff\xff\xff")
    for chunk in chunks:
        buffer.extend(chunk)
        while buffer:
            positions = [position for marker in markers if (position := buffer.find(marker)) >= 0]
            if not positions:
                keep = 2 if buffer.endswith(b"\xff\xff") else 1 if buffer.endswith(b"\xff") else 0
                del buffer[: len(buffer) - keep]
                break
            start = min(positions)
            del buffer[:start]
            if buffer[:3] == b"\xff\xff\xfd":
                if len(buffer) < 20:
                    break
                frame = bytes(buffer[:20])
                parse_identify(frame)
                frames.append(("identify", frame))
                del buffer[:20]
                continue
            if len(buffer) < 7:
                break
            trailer = buffer.find(TRAILER, 7)
            if trailer < 0:
                if len(buffer) > 394:
                    del buffer[0]
                    continue
                break
            end = trailer + 3
            if end > 394:
                del buffer[0]
                continue
            encoded = bytes(buffer[:end])
            frames.append(("atcap", decode_supported(encoded)))
            del buffer[:end]
    return frames, bytes(buffer)


def parse_complete_stream(chunks) -> list[tuple[str, bytes]]:
    frames, trailing = split_stream(chunks)
    if trailing:
        raise ValueError("truncated trailing frame")
    return frames


def payload(frame: bytes) -> bytes:
    validate_atcap(frame)
    return frame[7 : 7 + frame[6]]


def decode_rtc(data: bytes) -> datetime.datetime:
    if len(data) != 8:
        raise ValueError("RTC is eight bytes")
    year, month, day, hour, minute, second = data[:6]
    milliseconds = int.from_bytes(data[6:8], "big")
    if not 0 <= milliseconds <= 999:
        raise ValueError("invalid RTC milliseconds")
    return datetime.datetime(2000 + year, month, day, hour, minute, second, milliseconds * 1000)


def encode_rtc(value: datetime.datetime) -> bytes:
    if not 2000 <= value.year <= 2255 or value.microsecond % 1000:
        raise ValueError("unrepresentable RTC value")
    milliseconds = value.microsecond // 1000
    return bytes((value.year - 2000, value.month, value.day, value.hour, value.minute, value.second)) + milliseconds.to_bytes(2, "big")


def decode_status(frame: bytes) -> dict:
    data = payload(frame)
    if frame[5] != 0x02 or len(data) != 19:
        raise ValueError("status response must be opcode 02 with N=19")
    return {
        "battery_raw": data[0],
        "battery_percent": data[0] * 100 // 255,
        "charge_raw": data[1],
        "temperature_raw": int.from_bytes(data[2:6], "big"),
        "rtc": decode_rtc(data[6:14]),
        "storage_raw": struct.unpack(">b", data[14:15])[0],
        "voltage_raw": struct.unpack(">f", data[15:19])[0],
    }


def decode_sync(frame: bytes) -> dict:
    data = payload(frame)
    if frame[5] != 0x03 or len(data) != 3:
        raise ValueError("sync response must be opcode 03 with N=3")
    return {"status": data[0], "total_count": int.from_bytes(data[1:3], "big")}


def decode_vibration(frame: bytes) -> dict:
    data = payload(frame)
    if frame[5] not in (0x30, 0x40) or len(data) < 16:
        raise ValueError("not a vibration sample frame")
    count = data[11]
    mask = data[12]
    encoding = data[15]
    scalar_count = mask.bit_count() * count
    sample_bytes = data[16:]
    scalars: list[int] = []
    if encoding == 0:
        if len(sample_bytes) != scalar_count:
            raise ValueError("wrong unsigned-8 sample length")
        scalars.extend(sample_bytes)
        midpoint = 128
    elif encoding == 1:
        if scalar_count % 2 or len(sample_bytes) != 3 * scalar_count // 2:
            raise ValueError("12-bit samples require complete pairs")
        for offset in range(0, len(sample_bytes), 3):
            b0, b1, b2 = sample_bytes[offset : offset + 3]
            scalars.extend(((b0 << 4) | (b1 >> 4), b2 | ((b1 & 0x0F) << 8)))
        midpoint = 2048
    elif encoding == 2:
        if len(sample_bytes) != 2 * scalar_count:
            raise ValueError("wrong unsigned-16 sample length")
        scalars.extend(value[0] for value in struct.iter_unpack(">H", sample_bytes))
        midpoint = 32768
    else:
        raise ValueError("unknown vibration encoding")
    return {
        "rtc": decode_rtc(data[:8]),
        "sequence": int.from_bytes(data[8:11], "big"),
        "time_samples": count,
        "channel_mask": mask,
        "sample_rate_hz": int.from_bytes(data[13:15], "big"),
        "encoding": encoding,
        "raw_scalars": scalars,
        "normalized_scalars": [(value - midpoint) / midpoint for value in scalars],
    }


def decode_motion_scalars(sample_bytes: bytes, mask: int, count: int, encoding: int) -> list[float]:
    regular_groups = (mask & 0xF7).bit_count()
    auxiliary = (mask >> 3) & 1
    regular_count = 3 * regular_groups
    scalars_per_time = regular_count + 4 * auxiliary
    expected_lengths = {0: scalars_per_time * count, 1: (regular_count + 8 * auxiliary) * count, 2: 2 * scalars_per_time * count}
    if encoding not in expected_lengths or len(sample_bytes) != expected_lengths[encoding]:
        raise ValueError("wrong motion encoding or sample length")
    output: list[float] = []
    offset = 0
    for _ in range(count):
        regular: list[int] = []
        auxiliary_values: list[int] = []
        if encoding in (0, 1):
            regular.extend(struct.unpack(f">{regular_count}b", sample_bytes[offset : offset + regular_count]))
            offset += regular_count
            if encoding == 0:
                auxiliary_values.extend(struct.unpack(f">{4 * auxiliary}b", sample_bytes[offset : offset + 4 * auxiliary]))
                offset += 4 * auxiliary
            else:
                auxiliary_values.extend(value[0] for value in struct.iter_unpack(">h", sample_bytes[offset : offset + 8 * auxiliary]))
                offset += 8 * auxiliary
        else:
            values = [value[0] for value in struct.iter_unpack(">h", sample_bytes[offset : offset + 2 * scalars_per_time])]
            offset += 2 * scalars_per_time
            regular, auxiliary_values = values[:regular_count], values[regular_count:]
        regular_scale = 128 if encoding in (0, 1) else 32768
        output.extend(value / regular_scale for value in regular)
        auxiliary_scale = 128 if encoding == 0 else 32768
        output.extend(value / auxiliary_scale for value in auxiliary_values)
    return output


def vector_hex(vectors: dict[str, dict], name: str) -> bytes:
    return bytes.fromhex(vectors[name]["hex"])


def test_bounded_discovery_and_control_surface(spec):
    method = spec["device"]["discovery"]["methods"][0]
    assert method["type"] == "bt_classic_inquiry"
    assert method["bt_classic"]["name"] == {"match": "prefix", "value": "SSE-TN1"}
    assert method["bt_classic"]["service_uuids"] == ["188607e4-ae98-4db6-8cce-6624c3015ddd"]
    assert spec["bluetooth_classic"]["profiles"] == [
        {
            "profile": "vendor",
            "uuid": "188607e4-ae98-4db6-8cce-6624c3015ddd",
            "role": "control",
            "secure": False,
            "verification": "reported",
            "notes": spec["bluetooth_classic"]["profiles"][0]["notes"],
        }
    ]
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["testing"]["status"] == "untested"
    assert not spec.get("entities")
    assert not spec.get("features")
    assert set(spec["commands"]) == {
        "identify_request",
        "identify_ack",
        "connect_rtc",
        "get_sensor_version",
        "get_sensor_info",
        "get_sensor_status",
        "get_sync_info",
        "stop_live",
        "ack_notification",
    }
    for command in spec["commands"].values():
        if "value" in command and command["value"][:3] == [0xFF, 0xFF, 0xFF]:
            assert command["value"][5] not in {0x92, 0x94, 0x96, 0xA0, 0xA1, 0xF2}
    field_names = {
        field["name"]
        for command in spec["commands"].values()
        for field in command.get("response", {}).get("format", [])
    }
    assert not field_names & {"swing_type", "impact_point", "swing_speed", "hit_speed", "spin", "energy", "probability"}


def test_fifteen_vectors_have_exact_frame_grammar(vectors):
    expected_names = {
        "identify_request", "identify_ack_ok", "identify_sensor_hello",
        "escape_decoded", "escape_encoded", "escape_n255_leading_ff",
        "connect_rtc", "get_sensor_version", "get_sensor_info",
        "get_sensor_status", "get_sync_info", "sensor_status_response",
        "sync_info_response", "stop_live", "vibration_sample",
    }
    assert set(vectors) == expected_names
    for name in expected_names - {"escape_n255_leading_ff", "escape_encoded"}:
        frame = vector_hex(vectors, name)
        if name.startswith("identify_"):
            parse_identify(frame)
        else:
            validate_atcap(frame)
            expected_wire = vector_hex(vectors, "escape_encoded") if name == "escape_decoded" else frame
            assert encode_supported(frame) == expected_wire
    assert decode_supported(vector_hex(vectors, "escape_encoded")) == vector_hex(vectors, "escape_decoded")


def test_fixed_commands_and_rtc_match_their_vectors(spec, vectors):
    for name in (
        "identify_request", "connect_rtc", "get_sensor_version", "get_sensor_info",
        "get_sensor_status", "get_sync_info", "stop_live",
    ):
        vector = vector_hex(vectors, name)
        if name == "connect_rtc":
            assert spec["commands"][name]["example_body"] == vectors[name]["hex"]
        else:
            assert bytes(spec["commands"][name]["value"]) == vector
    assert bytes(spec["commands"]["identify_ack"]["value"]) == vector_hex(vectors, "identify_ack_ok")
    expected_rtc = datetime.datetime(2020, 1, 2, 3, 4, 5, 6000)
    assert decode_rtc(payload(vector_hex(vectors, "connect_rtc"))) == expected_rtc
    assert make_frame(0x90, encode_rtc(expected_rtc)) == vector_hex(vectors, "connect_rtc")
    assert encode_rtc(decode_rtc(encode_rtc(expected_rtc))) == encode_rtc(expected_rtc)
    with pytest.raises(ValueError):
        decode_rtc(b"\x14\x02\x1e\x03\x04\x05\x00\x06")  # 2020-02-30 does not exist.


def test_identify_direction_compatibility_and_unchecked_reserved_byte(vectors):
    request = vector_hex(vectors, "identify_request")
    hello = vector_hex(vectors, "identify_sensor_hello")
    ack = vector_hex(vectors, "identify_ack_ok")
    assert request[5] == 2 and hello[5] == 0 and ack[5] == 1
    assert identify_compatible(hello)
    assert identify_ack(hello, ack) == ack
    with pytest.raises(ValueError, match="only sensor command 0"):
        identify_ack(request, ack)
    for offset, value in ((3, 1), (4, 2), (6, 1), (7, 0x17)):
        incompatible = bytearray(hello)
        incompatible[offset] = value
        failed = identify_ack(bytes(incompatible), ack)
        assert failed[6] == 2 and failed != ack
    unchecked = bytearray(hello)
    unchecked[16] = 0xA5
    parse_identify(bytes(unchecked))
    assert identify_compatible(bytes(unchecked))


def test_escape_positions_original_zero_and_deterministic_round_trips(vectors):
    decoded = vector_hex(vectors, "escape_decoded")
    wire = vector_hex(vectors, "escape_encoded")
    assert encode_native(decoded) == wire
    assert decode_native(wire) == decoded
    assert wire[9] == wire[13] == wire[14] == wire[16] == 0
    assert payload(decoded) == b"\xff\xff\x01\xff\xff\x00\xff"
    rng = random.Random(0xA7CA9)
    for _ in range(10_000):
        length = rng.randrange(256)
        data = rng.randbytes(length)
        if length == 255 and data[:1] == b"\xff":
            data = b"\xfe" + data[1:]
        frame = make_frame(rng.randrange(256), data)
        encoded = encode_supported(frame)
        assert decode_supported(encoded) == frame
        assert len(encoded) <= 393
    assert len(encode_native(make_frame(0xAA, b"\xff" * 254))) == 392
    assert len(encode_native(make_frame(0xAA, b"\xfe" + b"\xff" * 254))) == 393
    assert len(encode_native(make_frame(0xAA, b"\xff" * 255))) == 394


def test_n255_leading_ff_defect_is_preserved_but_rejected(vectors):
    vector = vectors["escape_n255_leading_ff"]
    source = vector["input"]
    data = bytes((source["first_payload_byte"],)) + bytes((source["remaining_payload_byte"],)) * (source["payload_length"] - 1)
    decoded = make_frame(source["opcode"], data)
    encoded = encode_native(decoded)
    assert encoded[7:10].hex(" ") == vector["expected"]["encoded_payload_prefix"]
    broken = decode_native(encoded)
    assert len(broken) - 11 == vector["expected"]["native_decoded_payload_length"] == 256
    assert broken != decoded
    with pytest.raises(ValueError, match="payload length"):
        validate_atcap(broken)
    with pytest.raises(ValueError, match="does not round-trip"):
        encode_supported(decoded)
    non_defective = make_frame(source["opcode"], b"\xfe" + data[1:])
    assert decode_supported(encode_supported(non_defective)) == non_defective


def test_fragmented_coalesced_stream_and_malformed_frames(vectors):
    expected = [
        ("identify", vector_hex(vectors, "identify_sensor_hello")),
        ("atcap", vector_hex(vectors, "escape_decoded")),
        ("atcap", vector_hex(vectors, "sensor_status_response")),
        ("atcap", vector_hex(vectors, "vibration_sample")),
    ]
    wire = b"\x00\x01" + vector_hex(vectors, "identify_sensor_hello") + vector_hex(vectors, "escape_encoded") + vector_hex(vectors, "sensor_status_response") + vector_hex(vectors, "vibration_sample")
    for chunks in ([wire], [bytes([value]) for value in wire], [wire[:2], wire[2:19], wire[19:47], wire[47:]]):
        assert parse_complete_stream(chunks) == expected
    bad_reserved = bytearray(vector_hex(vectors, "sensor_status_response"))
    bad_reserved[26] = 1
    with pytest.raises(ValueError, match="reserved"):
        parse_complete_stream([bytes(bad_reserved)])
    bad_length = bytearray(vector_hex(vectors, "sensor_status_response"))
    bad_length[6] += 1
    with pytest.raises(ValueError, match="payload length"):
        parse_complete_stream([bytes(bad_length)])
    with pytest.raises(ValueError, match="truncated"):
        parse_complete_stream([wire[:-1]])


def test_synthetic_status_and_sync_decoding(spec, vectors):
    status = decode_status(vector_hex(vectors, "sensor_status_response"))
    expected = vectors["sensor_status_response"]["expected"]
    assert status["battery_raw"] == expected["battery_raw"] == 204
    assert status["battery_percent"] == expected["battery_percent"] == 80
    assert status["charge_raw"] == expected["charge_raw"] == 1
    assert status["temperature_raw"] == expected["temperature_raw"] == 26
    assert status["rtc"] == datetime.datetime(2020, 1, 2, 3, 4, 5, 6000)
    assert status["storage_raw"] == expected["storage_raw"] == -5
    assert status["voltage_raw"] == expected["voltage_raw"] == 3.75
    assert decode_sync(vector_hex(vectors, "sync_info_response")) == {"status": 0, "total_count": 4660}
    fields = {field["name"]: field for field in spec["commands"]["get_sensor_status"]["response"]["format"]}
    assert fields["temperature_raw"]["endianness"] == "big" and "unit" not in fields["temperature_raw"]
    assert fields["rtc_millisecond"]["endianness"] == "big" and fields["rtc_millisecond"]["unit"] == "ms"
    assert fields["storage_raw"]["type"] == "int8"
    assert fields["voltage_raw"]["type"] == "float32" and fields["voltage_raw"]["endianness"] == "big"
    assert "unit" not in fields["voltage_raw"]
    assert "floor" in fields["battery_raw"]["notes"]


@pytest.mark.parametrize(
    ("raw", "percent"),
    [
        (0x02, 0),    # floor(200/255) = 0; round(x*100/255) or round(x*100/256) would give 1
        (204, 80),    # floor(x*100/256) would give 79
        (0xFF, 100),  # floor(x*100/256) would give 99
    ],
)
def test_battery_percent_is_floor_over_255(raw, percent):
    # The shipped vector (204) does not separate floor(x*100/255) from
    # round(x*100/256); these raw values do.
    data = bytes([raw, 1, 0, 0, 0, 0x1A]) + encode_rtc(datetime.datetime(2020, 1, 2, 3, 4, 5, 6000)) + b"\xfb" + struct.pack(">f", 3.75)
    status = decode_status(make_frame(0x02, data))
    assert status["battery_raw"] == raw
    assert status["battery_percent"] == percent


def test_vibration_vector_and_motion_field_wise_normalization(vectors):
    decoded = decode_vibration(vector_hex(vectors, "vibration_sample"))
    expected = vectors["vibration_sample"]["expected"]
    assert decoded["sequence"] == expected["sequence"] == 2
    assert decoded["time_samples"] == expected["time_samples"] == 2
    assert decoded["channel_mask"] == expected["channel_mask"] == 1
    assert decoded["sample_rate_hz"] == expected["sample_rate_hz"] == 2048
    assert decoded["encoding"] == expected["encoding"] == 1
    assert decoded["raw_scalars"] == expected["raw_scalars"] == [2748, 3567]
    assert decoded["normalized_scalars"] == expected["normalized_scalars"] == [0.341796875, 0.74169921875]
    assert decoded["rtc"] == datetime.datetime(2020, 1, 2, 3, 4, 5, 6000)
    # Mask 09 has one three-scalar regular group and four auxiliary values.
    mixed = struct.pack(">3b4h", 1, 2, 3, 1000, 2000, 3000, 4000)
    assert decode_motion_scalars(mixed, mask=0x09, count=1, encoding=1) == [
        1 / 128, 2 / 128, 3 / 128,
        1000 / 32768, 2000 / 32768, 3000 / 32768, 4000 / 32768,
    ]
    assert decode_motion_scalars(mixed, mask=0x09, count=1, encoding=1)[3:] != [1 / 32768, 2 / 32768, 3 / 32768, 1000 / 32768]
    with pytest.raises(ValueError, match="sample length"):
        decode_motion_scalars(mixed[:-1], mask=0x09, count=1, encoding=1)


def test_motion_encoding_two_regular_normalization():
    samples = struct.pack(">3h", -32768, 0, 16384)
    assert decode_motion_scalars(samples, mask=1, count=1, encoding=2) == [-1.0, 0.0, 0.5]


def test_manual_link_and_evidence_boundaries(spec):
    manuals = [item for item in spec["helpful_urls"] if item.get("kind") == "manual"]
    assert manuals and all("SSE-TN1W" in item["title"] + item["description"] for item in manuals)
    assert "untested" in spec["device"]["testing"]["status"]
    assert "synthetic" in spec["protocol_details"]["test_vectors"]["provenance"]
    forbidden = spec["protocol_details"]["scope"]["excluded"]
    assert set(forbidden) == {"derived_metrics", "memory_and_delete", "firmware", "live_start", "features"}


def test_identify_prefix_does_not_pin_the_minor(spec, vectors):
    prefixes = [spec["commands"]["identify_request"]["response"]["prefix"]]
    prefixes += [
        message["prefix"]
        for message in spec["bluetooth_classic"]["serial"]["unsolicited"]
        if message["name"] == "identify_sensor_hello"
    ]
    assert len(prefixes) == 2
    minor0 = bytearray(vector_hex(vectors, "identify_sensor_hello"))
    minor0[4] = 0
    for prefix in prefixes:
        assert prefix == "ff ff fd 00"
        for frame in (vector_hex(vectors, "identify_sensor_hello"), bytes(minor0)):
            assert frame.startswith(bytes.fromhex(prefix))
    assert identify_compatible(bytes(minor0))
    fields = {f["name"]: f for f in spec["commands"]["identify_request"]["response"]["format"]}
    assert fields["identify_minor"]["offset"] == 4
    assert fields["identify_command"]["offset"] == 5


def test_stop_live_is_an_ungated_stop(spec):
    stop = spec["commands"]["stop_live"]
    assert not stop.get("advanced")
    assert "advanced_reason" not in stop
