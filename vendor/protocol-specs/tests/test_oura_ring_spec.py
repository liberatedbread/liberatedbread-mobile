"""Independent standard-library Oura authentication and history-sync vectors.

AES-128 is transcribed from the public algorithm; framing, bundle normalization,
summary validation and cursor commits come only from the spec. No project or
upstream implementation is imported, and no real key, MAC or health record is used.
"""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "oura-ring.yaml"
MAX_CURSOR_ADVANCE_DS = 180 * 24 * 60 * 60 * 10


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


# --- AES-128, built only from integer operations -----------------------------


def gf_mul(left: int, right: int) -> int:
    result = 0
    for _ in range(8):
        if right & 1:
            result ^= left
        left = ((left << 1) ^ 0x11B) & 0xFF if left & 0x80 else (left << 1) & 0xFF
        right >>= 1
    return result


def gf_pow(value: int, exponent: int) -> int:
    result = 1
    while exponent:
        if exponent & 1:
            result = gf_mul(result, value)
        value = gf_mul(value, value)
        exponent >>= 1
    return result


def rotate_byte(value: int, count: int) -> int:
    return ((value << count) | (value >> (8 - count))) & 0xFF


SBOX = []
for _x in range(256):
    inverse = gf_pow(_x, 254) if _x else 0
    SBOX.append(inverse ^ rotate_byte(inverse, 1) ^ rotate_byte(inverse, 2) ^ rotate_byte(inverse, 3) ^ rotate_byte(inverse, 4) ^ 0x63)


def aes_round_keys(key: bytes) -> list[list[int]]:
    if len(key) != 16:
        raise ValueError("Oura authentication requires AES-128")
    words = [list(key[index : index + 4]) for index in range(0, 16, 4)]
    rcon = 1
    for index in range(4, 44):
        temp = words[index - 1][:]
        if index % 4 == 0:
            temp = [SBOX[value] for value in temp[1:] + temp[:1]]
            temp[0] ^= rcon
            rcon = gf_mul(rcon, 2)
        words.append([a ^ b for a, b in zip(words[index - 4], temp, strict=True)])
    return words


def add_round_key(state: list[int], words: list[list[int]], round_number: int) -> None:
    for column in range(4):
        for row in range(4):
            state[4 * column + row] ^= words[4 * round_number + column][row]


def mix_columns(state: list[int]) -> None:
    for column in range(4):
        a = state[4 * column : 4 * column + 4]
        state[4 * column : 4 * column + 4] = [
            gf_mul(a[0], 2) ^ gf_mul(a[1], 3) ^ a[2] ^ a[3],
            a[0] ^ gf_mul(a[1], 2) ^ gf_mul(a[2], 3) ^ a[3],
            a[0] ^ a[1] ^ gf_mul(a[2], 2) ^ gf_mul(a[3], 3),
            gf_mul(a[0], 3) ^ a[1] ^ a[2] ^ gf_mul(a[3], 2),
        ]


def aes_encrypt_block(key: bytes, block: bytes) -> bytes:
    if len(block) != 16:
        raise ValueError("AES block must be 16 bytes")
    words = aes_round_keys(key)
    state = list(block)
    add_round_key(state, words, 0)
    for round_number in range(1, 11):
        state = [SBOX[value] for value in state]
        shifted = [0] * 16
        for column in range(4):
            for row in range(4):
                shifted[4 * column + row] = state[4 * ((column + row) % 4) + row]
        state = shifted
        if round_number != 10:
            mix_columns(state)
        add_round_key(state, words, round_number)
    return bytes(state)


def encrypt_auth_nonce(key: bytes, nonce: bytes) -> bytes:
    if len(key) != 16 or len(nonce) != 15:
        raise ValueError("authentication needs a 16-byte key and 15-byte nonce")
    return aes_encrypt_block(key, nonce + b"\x01")


def test_nist_aes128_primitive_and_oura_vector(spec):
    assert aes_encrypt_block(
        bytes.fromhex("000102030405060708090a0b0c0d0e0f"),
        bytes.fromhex("00112233445566778899aabbccddeeff"),
    ).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"
    vector = spec["protocol_details"]["authentication"]["test_vector"]
    key = bytes.fromhex(vector["key_hex"])
    nonce = bytes.fromhex(vector["nonce_hex"])
    assert nonce + b"\x01" == bytes.fromhex(vector["padded_plaintext_hex"])
    ciphertext = encrypt_auth_nonce(key, nonce)
    assert ciphertext.hex() == vector["ciphertext_hex"] == "a38a8772d3acb6db5c2b516dd56987c8"
    assert (b"\x2f\x11\x2d" + ciphertext).hex() == vector["authenticate_request_hex"]
    with pytest.raises(ValueError):
        encrypt_auth_nonce(key, nonce + b"\x00")
    with pytest.raises(ValueError):
        encrypt_auth_nonce(key[:-1], nonce)


# --- Strict tag/length frames and history batches ---------------------------


def parse_frames(data: bytes) -> list[tuple[int, bytes]]:
    packets = []
    offset = 0
    while offset < len(data):
        if len(data) - offset < 2:
            raise ValueError("truncated frame header")
        tag, length = data[offset], data[offset + 1]
        end = offset + 2 + length
        if end > len(data):
            raise ValueError("truncated frame payload")
        packets.append((tag, data[offset + 2 : end]))
        offset = end
    return packets


ABSOLUTE_TIMESTAMP_THRESHOLD_MS = 100_000_000


def read_varint(data: bytes, offset: int, limit: int) -> tuple[int, int]:
    value = 0
    for index in range(10):
        if offset >= limit:
            raise ValueError("truncated timestamp varint")
        byte = data[offset]
        offset += 1
        if index == 9 and byte & 0x80:
            raise ValueError("overlong timestamp varint")
        if index == 9 and byte > 1:
            raise ValueError("timestamp varint exceeds uint64")
        value |= (byte & 0x7F) << (index * 7)
        if not byte & 0x80:
            return value, offset
    raise ValueError("overlong timestamp varint")


def parse_dfu_response(data: bytes, results: dict[int, str]) -> dict:
    frames = parse_frames(data)
    if len(frames) != 1 or frames[0][0] != 0x0F or len(frames[0][1]) != 1:
        raise ValueError("malformed DFU-entry response")
    result = data[2]
    if result not in results:
        raise ValueError("unknown DFU-entry result")
    return {"result": result, "meaning": results[result]}


def parse_extended_envelope(payload: bytes) -> list[dict]:
    events = []
    offset = 0
    previous_ms = None
    previous_ds = None
    while offset < len(payload):
        if len(payload) - offset < 3:
            raise ValueError("truncated bundled event")
        _control, tag, ext_len = payload[offset : offset + 3]
        offset += 3
        record_end = offset + ext_len
        if tag < 0x41 or record_end > len(payload):
            raise ValueError("malformed bundled event")
        encoded_ms, body_start = read_varint(payload, offset, record_end)
        is_delta = previous_ms is not None and encoded_ms < ABSOLUTE_TIMESTAMP_THRESHOLD_MS
        milliseconds = previous_ms + encoded_ms if is_delta else encoded_ms
        deciseconds = milliseconds // 100
        if is_delta and encoded_ms > 0 and deciseconds <= previous_ds:
            deciseconds = previous_ds + 1
        events.append({
            "tag": tag,
            "timestamp_milliseconds": milliseconds,
            "timestamp_deciseconds": deciseconds,
            "body": payload[body_start:record_end],
        })
        previous_ms, previous_ds = milliseconds, deciseconds
        offset = record_end
    if offset != len(payload):
        raise ValueError("envelope overrun")
    return events


class ExtendedEnvelopeReassembler:
    def __init__(self):
        self.buffer = bytearray()
        self.expected_size = None

    def feed(self, chunk: bytes) -> list[dict]:
        self.buffer.extend(chunk)
        events = []
        while True:
            if self.expected_size is None:
                if len(self.buffer) < 2:
                    break
                self.expected_size = int.from_bytes(self.buffer[:2], "little")
                if self.expected_size == 0:
                    raise ValueError("empty extended envelope")
            end = 2 + self.expected_size
            if len(self.buffer) < end:
                break
            envelope = bytes(self.buffer[2:end])
            del self.buffer[:end]
            self.expected_size = None
            events.extend(parse_extended_envelope(envelope))
        return events

    def require_complete(self):
        if self.expected_size is not None or self.buffer:
            raise ValueError("incomplete extended envelope at summary")


def decode_batch(data, requested_cursor: int, extended: bool = False) -> dict:
    notifications = [data] if isinstance(data, bytes) else data
    events = []
    summary = None
    reassembler = ExtendedEnvelopeReassembler()
    for notification in notifications:
        for tag, payload in parse_frames(notification):
            if tag >= 0x41:
                if len(payload) < 4:
                    raise ValueError("short history event")
                events.append({
                    "tag": tag,
                    "timestamp_deciseconds": int.from_bytes(payload[:4], "little"),
                    "body": payload[4:],
                })
            elif tag == 0x2F and payload[:1] == b"\x43":
                events.extend(reassembler.feed(payload[1:]))
            elif tag == 0x11 and not extended:
                if len(payload) != 6 or summary is not None:
                    raise ValueError("malformed or duplicate legacy summary")
                summary = {"bytes_left": int.from_bytes(payload[2:6], "little"), "result": 0}
            elif tag == 0x2F and payload[:1] == b"\x42" and extended:
                if len(payload) != 10 or summary is not None:
                    raise ValueError("malformed or duplicate extended summary")
                summary = {
                    "bytes_left": int.from_bytes(payload[4:8], "little"),
                    "buffer_id": payload[8],
                    "result": payload[9],
                }
    if summary is None:
        raise ValueError("missing summary")
    if extended:
        reassembler.require_complete()
        if summary["buffer_id"] != 0:
            raise ValueError("nonzero extended buffer ID")
    if summary["result"]:
        raise ValueError("nonzero extended result")
    accepted = []
    replayed = 0
    dropped_implausible = 0
    maximum = requested_cursor
    for event in accepted_candidates(events):
        timestamp = event["timestamp_deciseconds"]
        if timestamp < requested_cursor:
            replayed += 1
        elif timestamp > requested_cursor + MAX_CURSOR_ADVANCE_DS:
            dropped_implausible += 1
        else:
            accepted.append(event)
            maximum = max(maximum, timestamp)
    if not accepted and summary["bytes_left"] > 0:
        raise ValueError("no progress with bytes remaining")
    return {
        "events": accepted,
        "replayed": replayed,
        "dropped_implausible": dropped_implausible,
        "bytes_left": summary["bytes_left"],
        "next_cursor": maximum + 1 if accepted else requested_cursor,
    }


def accepted_candidates(events):
    # A named generator keeps cursor filtering separate from transport parsing.
    yield from events


class CursorStore:
    def __init__(self):
        self.cursor = 0
        self.raw_events = []

    def commit(self, data, extended: bool = False):
        batch = decode_batch(data, self.cursor, extended)
        replacement = self.raw_events + batch["events"]
        next_cursor = batch["next_cursor"]
        self.raw_events = replacement
        self.cursor = next_cursor
        return batch

    def factory_reset(self):
        self.cursor = 0


def legacy_request(cursor: int, maximum: int, flags: int = -1) -> bytes:
    if not 0 <= cursor <= 0xFFFFFFFF or not 1 <= maximum <= 255:
        raise ValueError("invalid legacy history request")
    return b"\x10\x09" + struct.pack("<IBi", cursor, maximum, flags)


def extended_request(cursor_ds: int, maximum: int = 4096) -> bytes:
    if not 0 <= cursor_ds <= 0xFFFFFFFF or not 1 <= maximum <= 0xFFFF:
        raise ValueError("invalid extended history request")
    return b"\x2f\x0c\x41\x00" + struct.pack("<QH", cursor_ds * 100, maximum)


def test_clock_sync_connection_mode_and_product_info_reads(spec):
    details = spec["protocol_details"]
    history = details["history_sync"]
    # The six 18 03 requests are offset/length reads, not event registrations.
    assert "registration" not in history
    mode = history["connection_mode"]
    assert mode["request_hex"] == "160102"
    assert mode["required"] is False
    assert mode["response_tag"] == 0x17

    clock = history["clock_sync"]
    assert clock["response_tag"] == 0x13
    assert [vector["request_hex"] for vector in clock["test_vectors"]] == [
        "120900f153650000000002",
        "120900f1536500000000fa",
    ]
    for vector in clock["test_vectors"]:
        payload = struct.pack("<Qb", vector["unix_seconds"], vector["timezone_half_hours"])
        assert (b"\x12\x09" + payload).hex() == vector["request_hex"]

    slots = details["metadata"]["product_response"]["slots"]
    assert [(slot["offset"], slot["length"]) for slot in slots] == [
        (0x18, 16),
        (0x28, 9),
        (0x08, 16),
        (0x14, 16),
        (0x34, 4),
        (0x04, 16),
    ]
    for slot in slots:
        request = b"\x18\x03" + struct.pack("<HB", slot["offset"], slot["length"])
        assert request.hex() == slot["request_hex"]

    commands = spec["services"][0]["characteristics"][0]["commands"]
    assert {
        name: bytes(commands[name]["value"]).hex()
        for name in ("get_product_serial", "get_product_hardware", "get_product_code")
    } == {
        "get_product_serial": "1803080010",
        "get_product_hardware": "1803180010",
        "get_product_code": "1803280009",
    }


def test_unsupported_extended_history_reply_selects_legacy(spec):
    extended = spec["protocol_details"]["history_sync"]["extended"]
    frames = parse_frames(bytes.fromhex(extended["unsupported_reply"]["response_hex"]))
    assert frames == [(0x2F, b"\x00\x41")]


def test_extended_timestamp_varint_discriminator_and_bounds(spec):
    bundle = spec["protocol_details"]["history_sync"]["extended"]["bundle"]
    details = bundle["timestamp_varint"]
    assert details["absolute_threshold_ms"] == ABSOLUTE_TIMESTAMP_THRESHOLD_MS
    vector = details["multi_record_vector"]
    envelope = bytes.fromhex(vector["envelope_hex"])
    assert int.from_bytes(envelope[:2], "little") == len(envelope) - 2
    events = parse_extended_envelope(envelope[2:])
    assert [event["timestamp_milliseconds"] for event in events] == vector["expected_milliseconds"]
    assert [event["timestamp_deciseconds"] for event in events] == vector["expected_deciseconds"]
    assert [event["body"].hex() for event in events] == vector["expected_bodies_hex"]
    assert events[1]["timestamp_deciseconds"] == events[0]["timestamp_deciseconds"] + 1
    absolute_encoding = bytes.fromhex(vector["absolute_100000000_encoding_hex"])
    assert absolute_encoding.hex() == "80c2d72f"
    assert read_varint(absolute_encoding, 0, len(absolute_encoding)) == (100_000_000, 4)
    below_threshold = details["below_threshold_example"]
    assert read_varint(bytes.fromhex(below_threshold["encoding_hex"]), 0, 4) == (below_threshold["decoded_ms"], 4)
    assert below_threshold["decoded_ms"] == 99_967_232 < ABSOLUTE_TIMESTAMP_THRESHOLD_MS
    assert read_varint(b"\x80" * 9 + b"\x01", 0, 10) == (1 << 63, 10)
    with pytest.raises(ValueError, match="truncated"):
        read_varint(b"\x80", 0, 1)
    with pytest.raises(ValueError, match="truncated"):
        read_varint(b"\x80" * 9, 0, 9)
    with pytest.raises(ValueError, match="overlong"):
        read_varint(b"\x80" * 10, 0, 10)
    with pytest.raises(ValueError, match="exceeds uint64"):
        read_varint(b"\x80" * 9 + b"\x02", 0, 10)


def test_request_vectors_and_concatenated_frames(spec):
    history = spec["protocol_details"]["history_sync"]
    assert legacy_request(100, 8).hex() == history["legacy"]["request"]["example_hex"]
    example = history["extended"]["request"]["example"]
    assert extended_request(example["canonical_cursor_deciseconds"]).hex() == example["request_hex"]
    frames = parse_frames(bytes.fromhex("0d0639000000360f290100"))
    assert [tag for tag, _ in frames] == [0x0D, 0x29]
    with pytest.raises(ValueError, match="truncated"):
        parse_frames(bytes.fromhex("43086400000074657374ff"))
    with pytest.raises(ValueError, match="truncated"):
        parse_frames(b"\x43")


def test_sync_vectors_and_atomic_cursor_lifecycle(spec):
    vectors = spec["protocol_details"]["history_sync"]["sync_vectors"]
    first = vectors[0]
    store = CursorStore()
    batch = store.commit(bytes.fromhex(first["concatenated_input_hex"]))
    assert store.cursor == first["next_cursor_deciseconds"] == 101
    assert batch["events"][0]["body"] == b"test"
    assert batch["bytes_left"] == 0

    replay = vectors[1]
    store.cursor = replay["requested_cursor_deciseconds"]
    batch = store.commit(bytes.fromhex(replay["event_hex"] + replay["summary_hex"]))
    assert batch["replayed"] == 1
    assert store.cursor == 100

    extended = vectors[2]
    store.factory_reset()
    batch = store.commit(bytes.fromhex(extended["bundle_packet_hex"] + extended["summary_hex"]), extended=True)
    event = batch["events"][0]
    assert event["timestamp_milliseconds"] == 100
    assert event["timestamp_deciseconds"] == 1
    assert event["body"] == b"\xbb\xcc"
    assert store.cursor == 2

    archive = list(store.raw_events)
    assert len(archive) == 2
    store.factory_reset()
    assert store.cursor == 0
    assert store.raw_events == archive
    assert {(event["tag"], event["timestamp_deciseconds"], event["body"]) for event in store.raw_events} == {
        (event["tag"], event["timestamp_deciseconds"], event["body"]) for event in archive
    }


def test_malformed_batches_never_advance_cursor(spec):
    vectors = spec["protocol_details"]["history_sync"]["sync_vectors"]
    store = CursorStore()
    store.cursor = 100
    for vector in vectors[3:]:
        data = vector.get("summary_hex") or vector.get("input_hex")
        with pytest.raises(ValueError):
            store.commit(bytes.fromhex(data), extended="Extended nonzero" in vector["name"])
        assert store.cursor == 100
        assert store.raw_events == []


def test_extended_envelope_reassembly_across_notifications(spec):
    extended = spec["protocol_details"]["history_sync"]["sync_vectors"][2]
    bundle = extended["bundle_packet_hex"]
    summary = extended["summary_hex"]
    expected = decode_batch(bytes.fromhex(bundle + summary), 0, extended=True)
    notification_variants = [
        ["2f024306", "2f084300aa430364bbcc", summary],
        ["2f05430600aa43", "2f05430364bbcc", summary],
    ]
    for notifications in notification_variants:
        batch = decode_batch([bytes.fromhex(value) for value in notifications], 0, extended=True)
        assert batch == expected
        assert batch["events"][0]["body"] == b"\xbb\xcc"
        assert batch["next_cursor"] == 2


def test_summary_with_partial_extended_envelope_is_atomic(spec):
    extended = spec["protocol_details"]["history_sync"]["sync_vectors"][2]
    store = CursorStore()
    archive = [{"tag": 67, "timestamp_deciseconds": 1, "body": b"archive"}]
    store.raw_events = list(archive)
    notifications = [
        bytes.fromhex(extended["bundle_packet_hex"]),
        bytes.fromhex("2f024306"),
        bytes.fromhex(extended["summary_hex"]),
    ]
    with pytest.raises(ValueError, match="incomplete extended envelope"):
        store.commit(notifications, extended=True)
    assert store.cursor == 0
    assert store.raw_events == archive


def test_no_progress_aborts_and_mixed_poison_batch_commits_valid(spec):
    replay = spec["protocol_details"]["history_sync"]["sync_vectors"][1]
    store = CursorStore()
    store.cursor = 100
    replay_with_backlog = bytes.fromhex(replay["event_hex"] + "1106010001000000")
    with pytest.raises(ValueError, match="no progress with bytes remaining"):
        store.commit(replay_with_backlog)
    assert store.cursor == 100
    assert store.raw_events == []

    valid = b"\x43\x06" + struct.pack("<I", 100) + b"ok"
    poison = b"\x43\x04" + struct.pack("<I", 100 + MAX_CURSOR_ADVANCE_DS + 1)
    summary = b"\x11\x06\x02\x00" + struct.pack("<I", 0)
    batch = store.commit(poison + valid + summary)
    assert batch["dropped_implausible"] == 1
    assert [event["timestamp_deciseconds"] for event in batch["events"]] == [100]
    assert batch["events"][0]["body"] == b"ok"
    assert store.cursor == 101
    assert store.raw_events == batch["events"]


def test_extended_summary_rejects_nonzero_buffer_atomically(spec):
    summary = bytearray.fromhex(spec["protocol_details"]["history_sync"]["extended"]["summary"]["successful_empty_hex"])
    summary[10] = 1
    store = CursorStore()
    store.cursor = 100
    with pytest.raises(ValueError, match="buffer ID"):
        store.commit(bytes(summary), extended=True)
    assert store.cursor == 100
    assert store.raw_events == []


def test_dfu_entry_command_feature_and_synthetic_results(spec):
    details = spec["protocol_details"]["dfu_entry"]
    assert details["result_frame_offset"] == 2
    for vector in details["test_vectors"]:
        parsed = parse_dfu_response(bytes.fromhex(vector["frame_hex"]), details["results"])
        assert parsed["result"] == vector["result"]
        assert parsed["meaning"] == details["results"][vector["result"]]
    with pytest.raises(ValueError, match="unknown DFU-entry result"):
        parse_dfu_response(bytes.fromhex("0f0103"), details["results"])
    with pytest.raises(ValueError, match="malformed DFU-entry response"):
        parse_dfu_response(bytes.fromhex("0f00"), details["results"])

    commands = spec["services"][0]["characteristics"][0]["commands"]
    assert commands["enter_dfu"]["advanced"] is True
    # Flags 0x00 keeps the battery and sleep checks; 0xff forces past both
    # (open_oura@ef5d6c3 docs/firmware-update.md; tools/oura_protocol.py:237).
    assert commands["enter_dfu"]["value"] == [0x0E, 0x01, 0x00]
    assert 0xFF not in commands["enter_dfu"]["value"]
    assert commands["enter_dfu"]["value"] != commands["factory_reset"]["value"]
    feature = next(item for item in spec["features"] if item["type"] == "firmware_update")
    dfu = feature["dfu"]
    assert dfu["mechanisms"] == ["vendor_ble", "custom"]
    assert dfu["dfu_mode"]["service_uuids"] == ["00060000-f8ce-11e4-abf4-0002a5d5c51b"]
    assert dfu["dfu_mode"]["address_offset"] == 0
    assert "transport" not in dfu
    assert dfu["enter"] == {"how": "command", "command": "enter_dfu"}
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["image"]["algorithm"] == "unknown"
    assert dfu["image"]["encrypted"] is True
    assert dfu["image"]["source"] == "bundled_in_app"
    assert dfu["image"]["format"].startswith("Infineon/Cypress CYACD2")
    assert "Ten stock variants" in dfu["image"]["notes"]
    assert "recommended downgrades or a demonstrated restore path" in dfu["image"]["notes"]
    assert dfu["recovery"]["interrupted"] == "unknown"
    evidence = spec["evidence"]
    assert "request shape and protocol context" in evidence["public_implementation"]
    assert "forced 0xff" in evidence["official_app_static_review"]
    assert "exact result mapping" in evidence["official_app_static_review"]
    assert "not attributed to open_oura" in evidence["official_app_static_review"]


def test_metadata_vector_and_declared_boundaries(spec):
    firmware = spec["protocol_details"]["metadata"]["firmware_response"]["test_vector"]
    packet = parse_frames(bytes.fromhex(firmware["frame_hex"]))[0]
    assert packet[0] == 9
    payload = packet[1]
    assert ".".join(str(value) for value in payload[3:6]) == firmware["firmware"]
    assert ":".join(f"{value:02x}" for value in reversed(payload[12:18])) == firmware["display_mac"] == "aa:bb:cc:dd:ee:ff"
    battery = spec["protocol_details"]["metadata"]["battery_response"]["test_vector"]
    assert parse_frames(bytes.fromhex(battery["frame_hex"]))[0][1][0] == battery["percent"] == 57

    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["testing"]["status"] == "untested"
    write = spec["services"][0]["characteristics"][0]
    assert write["commands"]["factory_reset"]["advanced"] is True
    assert write["commands"]["install_auth_key_after_factory_reset"]["advanced"] is True
    assert write["commands"]["install_auth_key_after_factory_reset"]["parameters"]["auth_key"]["min_length"] == 16
    out_of_scope = " ".join(spec["protocol_details"]["out_of_scope"])
    assert "live heart rate or SpO2" in out_of_scope
    assert "RData" in out_of_scope
    assert not spec.get("entities")
