"""Independent stdlib Nura GAIA/AES-GCM/session and firmware-606 codec tests.

The AES/GHASH implementation and stream/session transcription import no project
or upstream code. All key/nonce/challenge/profile values are public synthetic
fixtures; no real credential, identifier, hearing profile or audio data is used.
"""

from __future__ import annotations

import hmac
import math
import re
import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "nura-nuraphone.yaml"
MAX_COUNTER = 0x7FFFFFFF


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


# --- AES-128 and GCM with a caller-supplied direct J0 ------------------------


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
        raise ValueError("Nura sessions require AES-128")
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


def galois_multiply(left: int, right: int) -> int:
    result = 0
    value = left
    reduction = 0xE1000000000000000000000000000000
    for bit in range(128):
        if right & (1 << (127 - bit)):
            result ^= value
        value = value >> 1 if not value & 1 else (value >> 1) ^ reduction
    return result


def ghash(key: bytes, aad: bytes, ciphertext: bytes) -> bytes:
    hash_subkey = int.from_bytes(aes_encrypt_block(key, bytes(16)), "big")
    result = 0
    for data in (aad, ciphertext):
        for offset in range(0, len(data), 16):
            block = data[offset : offset + 16].ljust(16, b"\x00")
            result = galois_multiply(result ^ int.from_bytes(block, "big"), hash_subkey)
    lengths = (len(aad) * 8).to_bytes(8, "big") + (len(ciphertext) * 8).to_bytes(8, "big")
    result = galois_multiply(result ^ int.from_bytes(lengths, "big"), hash_subkey)
    return result.to_bytes(16, "big")


def counter_block(nonce: bytes, counter: int, inbound: bool) -> bytes:
    if len(nonce) != 12 or not 1 <= counter <= MAX_COUNTER:
        raise ValueError("invalid nonce/counter")
    direction = 0x80000000 if inbound else 0
    return nonce + (direction | counter).to_bytes(4, "big")


def incremented_j0(j0: bytes) -> bytes:
    counter = int.from_bytes(j0[12:], "big") & MAX_COUNTER
    if counter >= MAX_COUNTER:
        raise ValueError("counter exhausted")
    direction = j0[12] & 0x80
    incremented = counter + 1
    return j0[:12] + bytes([direction | (incremented >> 24)]) + incremented.to_bytes(4, "big")[1:]


def ctr_crypt(key: bytes, j0: bytes, data: bytes) -> bytes:
    output = bytearray()
    current = j0
    for offset in range(0, len(data), 16):
        current = incremented_j0(current)
        stream = aes_encrypt_block(key, current)
        block = data[offset : offset + 16]
        output.extend(a ^ b for a, b in zip(block, stream, strict=False))
    return bytes(output)


def checked_advance(counter: int, steps: int) -> int:
    if counter < 1 or steps < 1 or counter + steps > MAX_COUNTER:
        raise ValueError("counter exhausted")
    return counter + steps


class SessionCrypto:
    def __init__(self, key: bytes, nonce: bytes, outbound: int = 1, inbound: int = 1):
        if len(key) != 16 or len(nonce) != 12:
            raise ValueError("Nura needs a 16-byte key and fresh 12-byte nonce")
        if not 1 <= outbound <= MAX_COUNTER or not 1 <= inbound <= MAX_COUNTER:
            raise ValueError("invalid initial counter")
        self.key = key
        self.nonce = nonce
        self.counters = {"out": outbound, "in": inbound}
        self.active = True

    def drop(self):
        self.active = False

    def _require_active(self):
        if not self.active:
            raise ValueError("discarded session")

    def seal(self, direction: str, plaintext: bytes) -> bytes:
        self._require_active()
        counter = self.counters[direction]
        steps = 1 + len(plaintext) // 16
        try:
            next_counter = checked_advance(counter, steps)
        except ValueError:
            self.drop()
            raise
        j0 = counter_block(self.nonce, counter, direction == "in")
        ciphertext = ctr_crypt(self.key, j0, plaintext)
        tag = bytes(a ^ b for a, b in zip(aes_encrypt_block(self.key, j0), ghash(self.key, b"", ciphertext), strict=True))
        self.counters[direction] = next_counter
        return tag + ciphertext

    def open(self, direction: str, packet: bytes) -> bytes:
        self._require_active()
        if len(packet) < 16:
            self.drop()
            raise ValueError("missing authentication tag")
        counter = self.counters[direction]
        steps = 1 + (len(packet) - 16) // 16
        try:
            next_counter = checked_advance(counter, steps)
        except ValueError:
            self.drop()
            raise
        j0 = counter_block(self.nonce, counter, direction == "in")
        tag, ciphertext = packet[:16], packet[16:]
        expected = bytes(a ^ b for a, b in zip(aes_encrypt_block(self.key, j0), ghash(self.key, b"", ciphertext), strict=True))
        if not hmac.compare_digest(tag, expected):
            self.drop()
            raise ValueError("authentication tag mismatch")
        plaintext = ctr_crypt(self.key, j0, ciphertext)
        self.counters[direction] = next_counter
        return plaintext

    def gmac(self, direction: str, aad: bytes) -> bytes:
        self._require_active()
        counter = self.counters[direction]
        try:
            next_counter = checked_advance(counter, 1)
        except ValueError:
            self.drop()
            raise
        j0 = counter_block(self.nonce, counter, direction == "in")
        tag = bytes(a ^ b for a, b in zip(aes_encrypt_block(self.key, j0), ghash(self.key, aad, b""), strict=True))
        self.counters[direction] = next_counter
        return tag


# --- GAIA stream framing ------------------------------------------------------


def build_frame(raw_command: int, payload: bytes = b"", extended: bool = False) -> bytes:
    if not 0 <= raw_command <= 0xFFFF:
        raise ValueError("invalid raw command")
    if extended:
        if len(payload) > 0xFFFF:
            raise ValueError("extended payload too large")
        return b"\xff\x01\x02" + len(payload).to_bytes(2, "big") + b"\x68\x72" + raw_command.to_bytes(2, "big") + payload
    if len(payload) > 0xFF:
        raise ValueError("normal payload too large")
    return b"\xff\x01\x00" + bytes([len(payload)]) + b"\x68\x72" + raw_command.to_bytes(2, "big") + payload


def parse_frame(data: bytes) -> dict:
    if len(data) < 8 or data[0] != 0xFF:
        raise ValueError("short frame or bad SOF")
    if data[1] != 1:
        raise ValueError("unsupported version")
    extended = bool(data[2] & 0x02)
    header = 9 if extended else 8
    if len(data) < header:
        raise ValueError("short extended header")
    length = int.from_bytes(data[3:5], "big") if extended else data[3]
    if len(data) != header + length:
        raise ValueError("length mismatch or trailing CRC")
    vendor_offset = 5 if extended else 4
    command_offset = 7 if extended else 6
    if int.from_bytes(data[vendor_offset : vendor_offset + 2], "big") != 0x6872:
        raise ValueError("wrong vendor")
    raw_command = int.from_bytes(data[command_offset : command_offset + 2], "big")
    return {
        "extended": extended,
        "raw_command": raw_command,
        "command": raw_command & 0x1FFF,
        "payload": data[header:],
    }


def parse_stream(chunks) -> list[dict]:
    buffer = bytearray()
    frames = []
    discarded_garbage = False
    for chunk in chunks:
        buffer.extend(chunk)
        while buffer:
            if buffer[0] != 0xFF:
                discarded_garbage = True
                del buffer[0]
                continue
            if len(buffer) < 4:
                break
            header = 9 if buffer[2] & 0x02 else 8
            if len(buffer) < header:
                break
            length = int.from_bytes(buffer[3:5], "big") if header == 9 else buffer[3]
            total = header + length
            if len(buffer) < total:
                break
            frames.append(parse_frame(bytes(buffer[:total])))
            del buffer[:total]
            discarded_garbage = False
    if buffer:
        raise ValueError("truncated trailing frame")
    if discarded_garbage:
        raise ValueError("trailing garbage")
    return frames


class CommandSession:
    def __init__(self, key: bytes, nonce: bytes):
        self.key = key
        self.crypto = SessionCrypto(key, nonce)
        self.validations = set()
        self.pending = False

    @property
    def active(self):
        return self.crypto.active

    def drop(self):
        self.crypto.drop()
        self.pending = False

    def _fail(self, message: str):
        self.drop()
        raise ValueError(message)

    def rebuild(self, nonce: bytes):
        if self.active:
            raise ValueError("cannot rebuild an active session")
        if nonce == self.crypto.nonce:
            raise ValueError("fresh nonce required")
        return CommandSession(self.key, nonce)

    def validate_challenges(self, outbound_ok: bool = True, inbound_ok: bool = True):
        self.crypto._require_active()
        if not outbound_ok:
            self._fail("challenge mismatch")
        self.crypto.gmac("out", bytes(range(16)))
        self.validations.add("outbound")
        if not inbound_ok:
            self._fail("challenge mismatch")
        self.crypto.gmac("in", b"Kyle is awesome!")
        self.validations.add("inbound")

    def send_application(self, plaintext: bytes = b"\x00\x7f") -> bytes:
        self.crypto._require_active()
        if self.validations != {"outbound", "inbound"}:
            raise ValueError("challenge validation required")
        if self.pending:
            raise ValueError("command already pending")
        packet = self.crypto.seal("out", plaintext)
        self.pending = True
        return packet

    def timeout(self):
        self._fail("response timeout")

    def receive(self, packet: bytes, status: int = 0, malformed: bool = False, late: bool = False) -> bytes:
        if late or not self.active or not self.pending:
            self.drop()
            raise ValueError("late or unsolicited reply")
        try:
            if malformed:
                raise ValueError("malformed response frame")
            if status:
                raise ValueError("nonzero response status")
            plaintext = self.crypto.open("in", packet)
        except ValueError:
            self.drop()
            raise
        self.pending = False
        return plaintext


# --- Application payload codecs ----------------------------------------------


def decode_battery(data: bytes) -> dict:
    if len(data) != 11:
        raise ValueError("battery payload must be exactly 11 bytes")
    percent = data[3]
    if percent > 100:
        raise ValueError("invalid battery percentage")
    return {
        "battery_mv": int.from_bytes(data[0:2], "big"),
        "battery_level_raw": data[2],
        "percent": percent,
        "charger_state_raw": data[4],
        "charger_mv": int.from_bytes(data[5:7], "big"),
        "charger_level_raw": data[7],
        "ntc_mv": int.from_bytes(data[8:10], "big"),
        "ntc_level_raw": data[10],
    }


def decode_anc(data: bytes) -> str:
    modes = {b"\x00\x00": "off", b"\x01\x00": "anc", b"\x00\x01": "passthrough"}
    if data not in modes:
        raise ValueError("ANC flags are missing or not mutually exclusive")
    return modes[data]


# Transcribed independently from three public sources, which agree with each
# other and with the official Android 4.5.4 app. Jura's Python codecs
# (api/jura/codecs.py) list other values at levels -2, -1, +1 and +3:
# Jura@0cddae18 jura/Protocol/GaiaConstants.swift (kickitParams),
# NuraLib@184d9204 src/NuraLib/Protocol/NuraResponseParsers.cs:215-223 and
# OpenNura@246fce78 opennura/Protocol/GaiaConstants.swift:174-181.
IMMERSION_TABLE = {
    -2: (0, 4, 0),
    -1: (0, 4, 1),
    0: (0, 4, 2),
    1: (1, 2, 2),
    2: (2, 2, 2),
    3: (3, 0, 2),
    4: (4, 0, 2),
}
BUTTON_FUNCTIONS = {
    0: "none",
    1: "play_pause",
    2: "next_track",
    3: "previous_track",
    4: "volume_up",
    5: "volume_down",
    6: "voice_assistant",
    7: "toggle_anc",
    8: "toggle_social",
}
BUTTON_NAMES = ("left_single_tap", "right_single_tap", "left_double_tap", "right_double_tap", "left_hold", "right_hold")


def encode_immersion(profile_id: int, level: int) -> bytes:
    if not 0 <= profile_id <= 7 or level not in IMMERSION_TABLE:
        raise ValueError("invalid profile or immersion level")
    return b"\x00\x4c" + bytes([profile_id, *IMMERSION_TABLE[level]])


def decode_immersion(data: bytes) -> int:
    for level, triplet in IMMERSION_TABLE.items():
        if data == bytes(triplet):
            return level
    raise ValueError("unknown immersion triplet")


def decode_buttons(data: bytes) -> dict:
    if len(data) != 6 or any(value not in BUTTON_FUNCTIONS for value in data):
        raise ValueError("invalid six-byte button map")
    return {name: BUTTON_FUNCTIONS[value] for name, value in zip(BUTTON_NAMES, data, strict=True)}


def decode_profile_name(data: bytes) -> str | None:
    if len(data) != 33:
        raise ValueError("profile name must be 33 bytes")
    if data[0] != 1:
        return None
    return data[1:].split(b"\x00", 1)[0].decode("utf-8", errors="strict")


def decode_hearing_signature(data: bytes) -> dict:
    if len(data) != 101:
        raise ValueError("hearing signature must be 101 bytes")
    values = struct.unpack(">25f", data[1:])
    if not all(math.isfinite(value) for value in values):
        raise ValueError("non-finite hearing-signature float")
    return {"valid": bool(data[0]), "colour_raw": values[0], "left_db": values[1:13], "right_db": values[13:25]}


# --- Tests --------------------------------------------------------------------

DAY_MICROSECONDS = 86_400_000_000


def official_offline_age_accepted(age_microseconds: int) -> bool:
    if age_microseconds >= 0:
        in_days = age_microseconds // DAY_MICROSECONDS
    else:
        in_days = -((-age_microseconds) // DAY_MICROSECONDS)
    return in_days <= 30


def official_offline_mode_offered(
    expiry_delta_microseconds: int | None,
    persisted_user: bool = True,
    auth_fields_present: bool = True,
) -> bool:
    return (
        persisted_user
        and auth_fields_present
        and expiry_delta_microseconds is not None
        and expiry_delta_microseconds > 0
    )


def test_official_android_offline_gate_boundaries(spec):
    android = spec["protocol_details"]["official_android"]
    gates = android["offline_gates"]
    age = gates["last_online_age"]
    assert age["predicate"] == "difference.inDays <= 30"
    assert age["reject_from_age_microseconds"] == 31 * DAY_MICROSECONDS
    assert age["accept_through_age_microseconds"] == 31 * DAY_MICROSECONDS - 1
    for vector in age["test_vectors"]:
        assert official_offline_age_accepted(vector["age_microseconds"]) is vector["accepted"], vector["name"]
    assert official_offline_age_accepted(30 * DAY_MICROSECONDS) is True
    assert official_offline_age_accepted(31 * DAY_MICROSECONDS - 1) is True
    assert official_offline_age_accepted(31 * DAY_MICROSECONDS) is False
    assert official_offline_age_accepted(31 * DAY_MICROSECONDS + 1) is False

    for vector in gates["token_expiry"]["test_vectors"]:
        assert official_offline_mode_offered(vector["expiry_delta_microseconds"]) is vector["offered"], vector["name"]
    assert official_offline_mode_offered(None) is False
    assert official_offline_mode_offered(1, persisted_user=False) is False
    assert official_offline_mode_offered(1, auth_fields_present=False) is False

    assert "active-session timer" in gates["scope"]
    assert "before headset challenge/GMAC authentication succeeds" in age["timestamp_write"]
    assert "non-portable" in android["storage"]["normal"]
    assert "may survive" in android["storage"]["fallback"]
    assert "reviewed third-party owner export" in android["storage"]["owner_export"]
    assert "remains excluded" in android["profile_paths"]["local_delete"]
    assert "Do not claim all profile management fails offline" in android["profile_paths"]["boundary"]


def test_aes_and_standard_gcm_primitives():
    assert aes_encrypt_block(
        bytes.fromhex("000102030405060708090a0b0c0d0e0f"),
        bytes.fromhex("00112233445566778899aabbccddeeff"),
    ).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"
    # Standard AES-GCM empty-message vector: 96-bit nonce means J0=nonce||1.
    crypto = SessionCrypto(bytes(16), bytes(12))
    assert crypto.gmac("out", b"").hex() == "58e2fccefa7e3061367f1d57a4e7455a"


def test_synthetic_battery_crypto_and_wrapper_vectors(spec):
    vectors = spec["protocol_details"]["session_crypto"]["synthetic_vectors"]
    key = bytes.fromhex(vectors["key_hex"])
    nonce = bytes.fromhex(vectors["nonce_hex"])
    crypto = SessionCrypto(key, nonce)
    request = crypto.seal("out", bytes.fromhex(vectors["battery_request"]["plaintext_hex"]))
    expected_request = vectors["battery_request"]
    assert request.hex() == expected_request["tag_ciphertext_hex"]
    assert crypto.counters["out"] == expected_request["next_outbound_counter"] == 2
    frame = build_frame(0x0006, request)
    assert frame.hex() == expected_request["frame_hex"]
    assert parse_frame(frame)["payload"] == request

    response = crypto.seal("in", bytes.fromhex(vectors["battery_response"]["plaintext_with_wrapper_hex"]))
    expected_response = vectors["battery_response"]
    assert response.hex() == expected_response["tag_ciphertext_hex"]
    response_frame = build_frame(0x800A, b"\x00" + response)
    assert response_frame.hex() == expected_response["frame_hex"]
    outer = parse_frame(response_frame)
    assert outer["raw_command"] == 0x800A and outer["command"] == 0x000A
    assert outer["payload"][0] == 0
    # Use an independent fresh inbound context for receive-side verification.
    receiver = SessionCrypto(key, nonce)
    plaintext = receiver.open("in", outer["payload"][1:])
    assert plaintext.hex() == expected_response["plaintext_with_wrapper_hex"]
    decoded = decode_battery(plaintext[1:])
    assert decoded == expected_response["expected"]
    assert receiver.counters["in"] == 2


def test_challenge_post_handshake_counter_and_tamper_rules(spec):
    vectors = spec["protocol_details"]["session_crypto"]["synthetic_vectors"]
    key = bytes.fromhex(vectors["key_hex"])
    nonce = bytes.fromhex(vectors["nonce_hex"])
    crypto = SessionCrypto(key, nonce)
    response = crypto.gmac("out", bytes.fromhex(vectors["challenge_hex"]))
    assert response.hex() == vectors["challenge_response_gmac_hex"]
    validate_frame = build_frame(0x0003, nonce + response)
    assert validate_frame.hex() == vectors["validate_request_frame_hex"]
    validation = crypto.gmac("in", b"Kyle is awesome!")
    assert validation.hex() == vectors["headset_validation_gmac_hex"]
    assert build_frame(0x8003, b"\x00" + validation).hex() == vectors["headset_validation_response_frame_hex"]
    assert crypto.counters == {"out": 2, "in": 2}
    first_command = crypto.seal("out", b"\x00\x7f")
    expected = vectors["post_handshake_battery_request"]
    assert first_command.hex() == expected["tag_ciphertext_hex"]
    assert crypto.counters["out"] == expected["next_outbound_counter"] == 3

    before = crypto.counters["in"]
    sender = SessionCrypto(key, nonce, inbound=before)
    packet = bytearray(sender.seal("in", b"\x00\x7f"))
    packet[0] ^= 1
    with pytest.raises(ValueError, match="tag mismatch"):
        crypto.open("in", bytes(packet))
    assert crypto.counters["in"] == before
    assert crypto.active is False

    short_packet_receiver = SessionCrypto(key, nonce)
    with pytest.raises(ValueError, match="missing authentication tag"):
        short_packet_receiver.open("in", b"\x00" * 15)
    assert short_packet_receiver.active is False
    assert short_packet_receiver.counters["in"] == 1


def test_counter_lengths_direction_and_overflow():
    key = bytes(range(16))
    nonce = bytes(range(12))
    assert counter_block(nonce, 1, False)[-4:].hex() == "00000001"
    assert counter_block(nonce, 1, True)[-4:].hex() == "80000001"
    for length, expected in ((2, 2), (16, 3), (17, 3)):
        crypto = SessionCrypto(key, nonce)
        crypto.seal("out", bytes(length))
        assert crypto.counters["out"] == expected
    seal_overflow = SessionCrypto(key, nonce, outbound=MAX_COUNTER - 1)
    seal_before = dict(seal_overflow.counters)
    with pytest.raises(ValueError, match="counter exhausted"):
        seal_overflow.seal("out", bytes(16))
    assert seal_overflow.active is False
    assert seal_overflow.counters == seal_before
    with pytest.raises(ValueError, match="discarded session"):
        seal_overflow.seal("out", b"\x00")

    challenge = CommandSession(key, nonce)
    challenge.crypto.counters["out"] = MAX_COUNTER
    challenge_before = dict(challenge.crypto.counters)
    with pytest.raises(ValueError, match="counter exhausted"):
        challenge.validate_challenges()
    assert challenge.active is False
    assert challenge.crypto.counters == challenge_before
    with pytest.raises(ValueError, match="discarded session"):
        challenge.crypto.gmac("out", bytes(range(16)))
    with pytest.raises(ValueError, match="discarded session"):
        challenge.send_application()


def test_normal_extended_split_coalesced_and_malformed_frames(spec):
    extended = bytes.fromhex(spec["protocol_details"]["gaia_frame"]["extended_example_hex"])
    parsed = parse_frame(extended)
    assert parsed["extended"] is True and parsed["payload"] == b"\xaa\xbb\xcc\xdd"
    with pytest.raises(ValueError, match="length mismatch"):
        parse_frame(extended + b"\x00")
    wrong_vendor = bytearray(extended)
    wrong_vendor[5:7] = b"\x00\x00"
    with pytest.raises(ValueError, match="wrong vendor"):
        parse_frame(bytes(wrong_vendor))
    battery = bytes.fromhex(spec["protocol_details"]["session_crypto"]["synthetic_vectors"]["battery_request"]["frame_hex"])
    second = build_frame(0x0002)
    coalesced = battery + second
    assert len(parse_stream([coalesced])) == 2
    assert len(parse_stream([bytes([value]) for value in coalesced])) == 2
    assert len(parse_stream([b"\x00\x01" + battery])) == 1
    assert len(parse_stream([battery + b"\x00" + second])) == 2
    with pytest.raises(ValueError, match="trailing garbage"):
        parse_stream([coalesced + b"\x00"])
    with pytest.raises(ValueError, match="truncated trailing"):
        parse_stream([coalesced + b"\xff"])
    with pytest.raises(ValueError, match="missing authentication tag"):
        SessionCrypto(bytes(16), bytes(12)).open("in", b"\x00" * 15)


def ready_command_session(key: bytes, nonce: bytes) -> CommandSession:
    session = CommandSession(key, nonce)
    session.validate_challenges()
    session.send_application()
    return session


def test_timeout_drops_session_and_rebuild_requires_fresh_nonce():
    key = bytes(range(16))
    old = ready_command_session(key, bytes(range(12)))
    with pytest.raises(ValueError, match="response timeout"):
        old.timeout()
    assert old.active is False
    with pytest.raises(ValueError, match="discarded session"):
        old.crypto.seal("out", b"\x00\x7f")
    with pytest.raises(ValueError, match="fresh nonce required"):
        old.rebuild(old.crypto.nonce)

    fresh = old.rebuild(bytes(range(12, 24)))
    assert fresh.crypto.nonce != old.crypto.nonce
    assert fresh.crypto.counters == {"out": 1, "in": 1}
    with pytest.raises(ValueError, match="challenge validation required"):
        fresh.send_application()
    assert fresh.crypto.counters == {"out": 1, "in": 1}
    fresh.validate_challenges()
    assert fresh.crypto.counters == {"out": 2, "in": 2}
    fresh.send_application()
    assert fresh.crypto.counters["out"] == 3

    with pytest.raises(ValueError, match="late or unsolicited reply"):
        old.receive(bytes(16), late=True)
    assert old.active is False
    assert fresh.active is True


def test_command_session_malformed_status_and_tag_failures_drop():
    key = bytes(range(16))
    nonce = bytes(range(12))
    for kwargs, message in (({"malformed": True}, "malformed response frame"), ({"status": 1}, "nonzero response status")):
        session = ready_command_session(key, nonce)
        with pytest.raises(ValueError, match=message):
            session.receive(bytes(16), **kwargs)
        assert session.active is False

    session = ready_command_session(key, nonce)
    before = session.crypto.counters["in"]
    sender = SessionCrypto(key, nonce, inbound=before)
    packet = bytearray(sender.seal("in", b"\x00\x7f"))
    packet[0] ^= 1
    with pytest.raises(ValueError, match="tag mismatch"):
        session.receive(bytes(packet))
    assert session.crypto.counters["in"] == before
    assert session.active is False


def test_challenge_mismatch_drops_before_application_reuse():
    key = bytes(range(16))
    nonce = bytes(range(12))
    for kwargs in ({"outbound_ok": False}, {"inbound_ok": False}):
        session = CommandSession(key, nonce)
        with pytest.raises(ValueError, match="challenge mismatch"):
            session.validate_challenges(**kwargs)
        assert session.active is False
        with pytest.raises(ValueError, match="discarded session"):
            session.send_application()


def test_firmware_606_codecs_and_malformed_values(spec):
    vectors = spec["protocol_details"]["application_protocol"]["codec_vectors"]
    assert decode_anc(bytes.fromhex(vectors["anc_response_off_hex"])) == "off"
    assert decode_anc(bytes.fromhex(vectors["anc_response_anc_hex"])) == "anc"
    assert decode_anc(bytes.fromhex(vectors["anc_response_passthrough_hex"])) == "passthrough"
    with pytest.raises(ValueError):
        decode_anc(bytes.fromhex(vectors["malformed_examples"]["anc_both_flags_hex"]))
    assert encode_immersion(0, 2).hex() == vectors["immersion_level_2_request_profile_0_hex"]
    assert decode_immersion(bytes.fromhex(vectors["immersion_level_2_response_hex"])) == 2
    with pytest.raises(ValueError):
        decode_immersion(b"\xff\xff\xff")
    assert decode_buttons(bytes.fromhex(vectors["buttons_example_hex"])) == vectors["buttons_expected"]
    with pytest.raises(ValueError):
        decode_buttons(bytes([255, 0, 0, 0, 0, 0]))
    with pytest.raises(ValueError):
        decode_battery(b"\x0f\xa0")
    with pytest.raises(ValueError):
        decode_battery(bytes(12))
    with pytest.raises(ValueError):
        decode_battery(bytes.fromhex("0fa05565010012cc01f488"))

    synthetic_name = b"\x01" + b"TEST\x00".ljust(32, b"\x00")
    assert decode_profile_name(synthetic_name) == "TEST"
    with pytest.raises(ValueError):
        decode_profile_name(synthetic_name[:-1])
    with pytest.raises(UnicodeDecodeError):
        decode_profile_name(b"\x01" + b"\xff".ljust(32, b"\x00"))
    signature = b"\x01" + struct.pack(">25f", *([0.0] * 25))
    decoded = decode_hearing_signature(signature)
    assert decoded["valid"] and len(decoded["left_db"]) == len(decoded["right_db"]) == 12
    with pytest.raises(ValueError):
        decode_hearing_signature(signature[:-1])
    with pytest.raises(ValueError):
        decode_hearing_signature(b"\x01" + struct.pack(">25f", *([float("nan")] * 25)))


def test_declared_command_boundary(spec):
    catalog = spec["protocol_details"]["application_protocol"]["command_catalog"]
    assert set(catalog) == {
        "battery_get", "sleep_get", "sleep_set", "anc_get", "anc_set",
        "immersion_get", "immersion_set", "personalisation_get", "personalisation_set",
        "generic_mode_get", "hearing_signature", "profile_get", "profile_set",
        "profile_name_get", "buttons_get", "cable_get", "eu_attenuation_get",
    }
    for name, command in catalog.items():
        assert command["upstream_status"] == "CONFIRMED", name
        assert command["verification"] == "reported", name
        if command["access"] == "write":
            assert not command.get("advanced"), name
            assert command["notes"], name
            assert command["attended"], name
    for name in ("anc_set", "immersion_set", "personalisation_set", "profile_set"):
        assert "off-head" in catalog[name]["attended"]
    assert spec["device"]["integration"] == "identify_only"
    assert spec["device"]["testing"]["status"] == "untested"
    assert spec["device"]["protocol"] == "bluetooth_classic"
    assert not spec.get("commands")
    assert not spec.get("entities")
    core = next(item for item in spec["device"]["host_compatibility"] if item["stack"] == "corebluetooth" and item["link"] == "br_edr")
    assert core["status"] == "incompatible" and core["cause"]["missing_api"] == "rfcomm"


def test_spec_immersion_table_matches_the_published_sources(spec):
    operation = spec["protocol_details"]["application_protocol"]["command_catalog"]["immersion_get"]
    table = {int(k): tuple(v) for k, v in operation["response"]["level_table"].items()}
    assert table == IMMERSION_TABLE
    assert "differs" not in operation["response"].get("notes", "")


def test_immersion_set_declares_every_template_placeholder(spec):
    operation = spec["protocol_details"]["application_protocol"]["command_catalog"]["immersion_set"]
    placeholders = set(re.findall(r"\{(\w+)(?::\w+)?\}", operation["plaintext_request_template"]))
    assert placeholders == {"profile_id", "drc_raw", "lpf_raw", "gain_raw"}
    assert placeholders <= set(operation["parameters"])
    for name in ("drc_raw", "lpf_raw", "gain_raw"):
        assert operation["parameters"][name]["derived_from"] == "level"
