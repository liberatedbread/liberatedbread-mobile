#!/usr/bin/env python3
"""Independent checks of the EcoFlow power-station BLE spec (stdlib + yaml only).

Every example in the spec is rebuilt here from the rules the spec states: the
inner packet header with its CRC-8 and CRC-16, the outer 5A 5A frame, the
secp160r1 ECDH exchange, the MD5-derived IV and session key, AES-128-CBC with
PKCS#7 (and the zero-padded serial-keyed variant), the account-binding token,
the protobuf command payloads and status fields, and the fixed-offset legacy
heartbeats. AES-128 (FIPS-197), the curve arithmetic (SEC 2 secp160r1) and the
CRCs are transcribed below from their public definitions, so the test imports
nothing from this repository and no crypto library. MD5 comes from hashlib.

Every key, private scalar, random number, serial, user ID and address in the
vectors is invented. The vendor's key table is NOT reproduced: the vectors
carry one invented 16-byte table entry instead.
"""

from __future__ import annotations

import hashlib
import struct
from pathlib import Path

import pytest
import yaml

SPEC_PATH = Path(__file__).parents[1] / "device-specs/devices/ecoflow-ble.yaml"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
DETAILS = SPEC["protocol_details"]
VECTORS = DETAILS["test_vectors"]

SERVICE = "00000001-0000-1000-8000-00805f9b34fb"
WRITE_CHAR = "00000002-0000-1000-8000-00805f9b34fb"
NOTIFY_CHAR = "00000003-0000-1000-8000-00805f9b34fb"
COMPANY_ID = 0xB5B5


def h(text: str) -> bytes:
    return bytes.fromhex(text.replace(" ", ""))


# --- CRCs ---------------------------------------------------------------------


def crc8_smbus(data: bytes) -> int:
    """CRC-8/SMBUS: poly 0x07, init 0x00, no reflection, no final xor."""
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def crc16_arc(data: bytes) -> int:
    """CRC-16/ARC: poly 0x8005 reflected (0xA001), init 0x0000, no final xor."""
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


# --- AES-128 (FIPS-197) ---------------------------------------------------------


def _xtime(a: int) -> int:
    a <<= 1
    return (a ^ 0x11B) & 0xFF if a & 0x100 else a


def _gmul(a: int, b: int) -> int:
    result = 0
    while b:
        if b & 1:
            result ^= a
        a = _xtime(a)
        b >>= 1
    return result


def _build_sbox() -> list[int]:
    inverse = [0] * 256
    for i in range(1, 256):
        for j in range(1, 256):
            if _gmul(i, j) == 1:
                inverse[i] = j
                break
    box = []
    for i in range(256):
        x = y = inverse[i]
        for _ in range(4):
            x = ((x << 1) | (x >> 7)) & 0xFF
            y ^= x
        box.append(y ^ 0x63)
    return box


SBOX = _build_sbox()
INV_SBOX = [SBOX.index(i) for i in range(256)]
MIX = ((2, 3, 1, 1), (1, 2, 3, 1), (1, 1, 2, 3), (3, 1, 1, 2))
INV_MIX = ((14, 11, 13, 9), (9, 14, 11, 13), (13, 9, 14, 11), (11, 13, 9, 14))


def _round_keys(key: bytes) -> list[list[int]]:
    assert len(key) == 16
    words = [list(key[i:i + 4]) for i in range(0, 16, 4)]
    rcon = 1
    for i in range(4, 44):
        temp = list(words[i - 1])
        if i % 4 == 0:
            temp = [SBOX[b] for b in temp[1:] + temp[:1]]
            temp[0] ^= rcon
            rcon = _xtime(rcon)
        words.append([a ^ b for a, b in zip(words[i - 4], temp, strict=True)])
    return [sum(words[r * 4:r * 4 + 4], []) for r in range(11)]


def _shift_rows(state: list[int], inverse: bool = False) -> list[int]:
    out = [0] * 16
    for col in range(4):
        for row in range(4):
            src = (col - row) % 4 if inverse else (col + row) % 4
            out[col * 4 + row] = state[src * 4 + row]
    return out


def _mix_columns(state: list[int], matrix) -> list[int]:
    out = []
    for col in range(4):
        column = state[col * 4:col * 4 + 4]
        for row in range(4):
            out.append(
                _gmul(matrix[row][0], column[0]) ^ _gmul(matrix[row][1], column[1])
                ^ _gmul(matrix[row][2], column[2]) ^ _gmul(matrix[row][3], column[3])
            )
    return out


def aes_encrypt_block(key: bytes, block: bytes) -> bytes:
    keys = _round_keys(key)
    state = [b ^ k for b, k in zip(block, keys[0], strict=True)]
    for rnd in range(1, 11):
        state = _shift_rows([SBOX[b] for b in state])
        if rnd != 10:
            state = _mix_columns(state, MIX)
        state = [b ^ k for b, k in zip(state, keys[rnd], strict=True)]
    return bytes(state)


def aes_decrypt_block(key: bytes, block: bytes) -> bytes:
    keys = _round_keys(key)
    state = [b ^ k for b, k in zip(block, keys[10], strict=True)]
    for rnd in range(9, -1, -1):
        state = [INV_SBOX[b] for b in _shift_rows(state, inverse=True)]
        state = [b ^ k for b, k in zip(state, keys[rnd], strict=True)]
        if rnd:
            state = _mix_columns(state, INV_MIX)
    return bytes(state)


def cbc_encrypt(key: bytes, iv: bytes, data: bytes) -> bytes:
    assert len(data) % 16 == 0
    out, prev = b"", iv
    for i in range(0, len(data), 16):
        block = bytes(a ^ b for a, b in zip(data[i:i + 16], prev, strict=True))
        prev = aes_encrypt_block(key, block)
        out += prev
    return out


def cbc_decrypt(key: bytes, iv: bytes, data: bytes) -> bytes:
    assert len(data) % 16 == 0
    out, prev = b"", iv
    for i in range(0, len(data), 16):
        block = data[i:i + 16]
        out += bytes(a ^ b for a, b in zip(aes_decrypt_block(key, block), prev, strict=True))
        prev = block
    return out


def pkcs7_pad(data: bytes) -> bytes:
    n = 16 - len(data) % 16
    return data + bytes([n]) * n


def pkcs7_unpad(data: bytes) -> bytes:
    n = data[-1]
    assert 1 <= n <= 16 and data[-n:] == bytes([n]) * n
    return data[:-n]


def zero_pad(data: bytes) -> bytes:
    return data + b"\x00" * (-len(data) % 16)


# --- secp160r1 (SEC 2) ------------------------------------------------------------


def curve_params() -> dict[str, int]:
    c = DETAILS["session"]["curve"]
    return {k: int(c[k], 16) for k in ("p", "a", "b", "gx", "gy", "n")}


def ec_add(c, p1, p2):
    if p1 is None:
        return p2
    if p2 is None:
        return p1
    p = c["p"]
    (x1, y1), (x2, y2) = p1, p2
    if x1 == x2 and (y1 + y2) % p == 0:
        return None
    if p1 == p2:
        lam = (3 * x1 * x1 + c["a"]) * pow(2 * y1, -1, p) % p
    else:
        lam = (y2 - y1) * pow(x2 - x1, -1, p) % p
    x3 = (lam * lam - x1 - x2) % p
    return x3, (lam * (x1 - x3) - y1) % p


def ec_mul(c, k: int, point):
    result = None
    while k:
        if k & 1:
            result = ec_add(c, result, point)
        point = ec_add(c, point, point)
        k >>= 1
    return result


def on_curve(c, point) -> bool:
    if point is None:
        return False
    x, y = point
    if not (0 <= x < c["p"] and 0 <= y < c["p"]):
        return False
    return (y * y - (x * x * x + c["a"] * x + c["b"])) % c["p"] == 0


def point_bytes(point) -> bytes:
    return point[0].to_bytes(20, "big") + point[1].to_bytes(20, "big")


def peer_point(c, encoded: bytes):
    if len(encoded) != 40:
        raise ValueError("secp160r1 peer point must be exactly 40 bytes")
    point = (
        int.from_bytes(encoded[:20], "big"),
        int.from_bytes(encoded[20:], "big"),
    )
    if not on_curve(c, point):
        raise ValueError("peer point is off-curve, out of range, or at infinity")
    return point


def shared_secret_x(c, scalar: int, encoded_peer: bytes) -> bytes:
    if not 1 <= scalar < c["n"]:
        raise ValueError("ephemeral scalar must be in 1..n-1")
    shared = ec_mul(c, scalar, peer_point(c, encoded_peer))
    if shared is None:
        raise ValueError("ECDH returned the point at infinity")
    return shared[0].to_bytes(20, "big")


def key_table_entry(seed: bytes, table: bytes) -> tuple[int, bytes]:
    size = DETAILS["session"]["key_table"]["size_bytes"]
    if len(seed) != 2:
        raise ValueError("key-table seed must be two bytes")
    if len(table) != size:
        raise ValueError("key table has the wrong size")
    if seed[0] > 15:
        raise ValueError("key-table slot is outside 0..15")
    if seed[1] == 0:
        raise ValueError("key-table row is outside 1..255")
    offset = seed[0] * 16 + (seed[1] - 1) * 256
    if offset + 16 > size:
        raise ValueError("key-table read exceeds the table")
    return offset, bytes(table[offset:offset + 16])


# --- framing ------------------------------------------------------------------


def inner_packet(version, src, dst, cmd_set, cmd_id, payload=b"", seq=b"\x00" * 4,
                 dsrc=1, ddst=1, product=0x0D) -> bytes:
    """Inner packet as the spec's framing.inner_packet describes it."""
    head = bytes([0xAA, version]) + struct.pack("<H", len(payload))
    data = head + bytes([crc8_smbus(head), product]) + seq + b"\x00\x00"
    data += bytes([src, dst])
    if version & 0x0F >= 3:
        data += bytes([dsrc, ddst])
    data += bytes([cmd_set, cmd_id]) + payload
    return data + struct.pack("<H", crc16_arc(data))


def parse_inner(data: bytes, xor: bool = False) -> dict:
    assert data[0] == 0xAA
    assert crc8_smbus(data[:4]) == data[4]
    version = data[1]
    length = struct.unpack("<H", data[2:4])[0]
    seq = data[6:10]
    start = 16 if version & 0x0F == 2 else 18
    payload = data[start:start + length]
    if xor and version & 0x10 and seq[0]:
        payload = bytes(b ^ seq[0] for b in payload)
    return {
        "version": version, "seq": seq, "src": data[12], "dst": data[13],
        "cmd_set": data[start - 2], "cmd_id": data[start - 1], "payload": payload,
        "crc_ok": crc16_arc(data[:-2]) == struct.unpack("<H", data[-2:])[0],
    }


def outer_frame(frame_type: int, body: bytes) -> bytes:
    """5A 5A frame: type nibble, 0x01, LE length of body + 2, body, CRC-16/ARC."""
    data = b"\x5a\x5a" + bytes([frame_type << 4, 0x01]) + struct.pack("<H", len(body) + 2)
    data += body
    return data + struct.pack("<H", crc16_arc(data))


def parse_outer(frame: bytes) -> tuple[int, bytes]:
    assert frame[:2] == b"\x5a\x5a"
    length = struct.unpack("<H", frame[4:6])[0]
    assert len(frame) == 6 + length
    assert crc16_arc(frame[:-2]) == struct.unpack("<H", frame[-2:])[0]
    return frame[2] >> 4, frame[6:-2]


# --- protobuf (just enough) ------------------------------------------------------


def varint(n: int) -> bytes:
    out = b""
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out += bytes([b | 0x80])
        else:
            return out + bytes([b])


def pb_field(number: int, kind: str, value) -> bytes:
    if kind in ("bool", "uint32"):
        return varint(number << 3) + varint(int(value))
    if kind == "float":
        return varint((number << 3) | 5) + struct.pack("<f", value)
    raise ValueError(kind)


def pb_varint(data: bytes, i: int) -> tuple[int, int]:
    value = 0
    for position in range(10):
        if i >= len(data):
            raise ValueError("truncated protobuf varint")
        byte = data[i]
        i += 1
        if position == 9 and byte > 1:
            raise ValueError("protobuf varint exceeds 64 bits")
        value |= (byte & 0x7F) << (7 * position)
        if not byte & 0x80:
            return value, i
    raise ValueError("protobuf varint exceeds 10 bytes")


def pb_decode(
    data: bytes, *, varint_fields: set[int], float_fields: set[int]
) -> dict[int, object]:
    out, i = {}, 0
    while i < len(data):
        key, i = pb_varint(data, i)
        number, wire = key >> 3, key & 7
        if not 1 <= number <= (1 << 29) - 1:
            raise ValueError("invalid protobuf field number")
        if wire == 0:
            value, i = pb_varint(data, i)
            if number in varint_fields:
                out[number] = value
        elif wire == 1:
            if len(data) - i < 8:
                raise ValueError("truncated protobuf fixed64")
            i += 8
        elif wire == 2:
            length, i = pb_varint(data, i)
            if length > len(data) - i:
                raise ValueError("truncated protobuf length-delimited field")
            i += length
        elif wire == 5:
            if len(data) - i < 4:
                raise ValueError("truncated protobuf fixed32")
            if number in float_fields:
                out[number] = struct.unpack_from("<f", data, i)[0]
            i += 4
        else:
            raise ValueError(f"unsupported protobuf wire type {wire}")
    return out


# --- helpers over the spec -----------------------------------------------------


def characteristic(uuid: str) -> dict:
    for service in SPEC["services"]:
        for char in service.get("characteristics", []):
            if char["uuid"] == uuid:
                return char
    raise KeyError(uuid)


COMMANDS = characteristic(WRITE_CHAR)["commands"]
INDEX = DETAILS["command_index"]
V3_FIELDS = DETAILS["v3_protobuf"]


def session_material():
    c = curve_params()
    ecdh = VECTORS["ecdh"]
    d_client = int(ecdh["client_private_hex"], 16)
    shared = shared_secret_x(c, d_client, h(ecdh["device_public_hex"]))
    iv = hashlib.md5(shared).digest()
    temp_key = shared[:16]
    ki = VECTORS["key_info"]
    seed = h(ki["seed_hex"])
    table = bytearray(DETAILS["session"]["key_table"]["size_bytes"])
    offset, _ = key_table_entry(seed, bytes(table))
    table[offset:offset + 16] = h(ki["invented_table_entry_hex"])
    _, entry = key_table_entry(seed, bytes(table))
    session_key = hashlib.md5(entry + h(ki["srand_hex"])).digest()
    return iv, temp_key, session_key


# =============================================================================
# Tests
# =============================================================================


def test_crc_check_values_match_the_catalogue():
    checks = VECTORS["crc_checks"]
    assert crc8_smbus(b"123456789") == checks["crc8_smbus"] == 0xF4
    assert crc16_arc(b"123456789") == checks["crc16_arc"] == 0xBB3D


def test_aes_matches_fips197():
    v = VECTORS["fips197_aes128"]
    ct = aes_encrypt_block(h(v["key_hex"]), h(v["plaintext_hex"]))
    assert ct.hex() == v["ciphertext_hex"]
    assert aes_decrypt_block(h(v["key_hex"]), ct).hex() == v["plaintext_hex"]


@pytest.mark.parametrize("name", sorted(VECTORS["independent_plain_v2_frames"]["frames"]))
def test_independently_published_plain_frames_rebuild_from_the_rules(name):
    """A second, observation-based client published these whole frames. The
    header CRC-8 and trailing CRC-16 the spec states must reproduce them."""
    frame = VECTORS["independent_plain_v2_frames"]["frames"][name]
    entry = INDEX[name]
    built = inner_packet(entry["version"], entry["src"], entry["dst"],
                         entry["cmd_set"], entry["cmd_id"], h(entry["payload_hex"]))
    assert built.hex() == frame


@pytest.mark.parametrize("name", sorted(n for n, c in COMMANDS.items() if "value" in c))
def test_fixed_commands_are_their_indexed_inner_packets(name):
    entry = INDEX[name]
    built = inner_packet(entry["version"], entry["src"], entry["dst"],
                         entry["cmd_set"], entry["cmd_id"], h(entry["payload_hex"]))
    assert bytes(COMMANDS[name]["value"]) == built


@pytest.mark.parametrize("name", sorted(n for n, c in COMMANDS.items() if "template" in c))
def test_templated_commands_fill_to_their_example(name):
    """Fill each template with the example parameters, computing the CRC
    parameters per the rules, and compare to the indexed packet."""
    cmd, entry = COMMANDS[name], INDEX[name]
    example = entry["example"]
    expected = inner_packet(entry["version"], entry["src"], entry["dst"],
                            entry["cmd_set"], entry["cmd_id"], h(example["payload_hex"]))
    out = b""
    for item in cmd["template"]:
        if isinstance(item, int):
            out += bytes([item])
            continue
        pname = item.strip("{}")
        param = cmd["parameters"][pname]
        if param.get("auto") == "crc8":
            out += bytes([crc8_smbus(out[param.get("checksum_start", 0):])])
        elif pname == "crc16":
            out += struct.pack("<H", crc16_arc(out))
        elif param["type"] == "uint8":
            out += bytes([example[pname]])
        elif param["type"] == "bytes":
            out += h(example[pname])
        elif param["type"] == "uint16":
            out += struct.pack("<H", example[pname])
        else:
            raise AssertionError(param["type"])
    assert out == expected


@pytest.mark.parametrize("name", sorted(n for n, e in INDEX.items() if "v3_field" in e))
def test_v3_command_payloads_are_single_protobuf_fields(name):
    entry = INDEX[name]
    field = V3_FIELDS["config_write"][entry["v3_field"]]
    value = entry.get("v3_value", entry.get("example", {}).get("percent"))
    payload = entry.get("payload_hex") or entry["example"]["payload_hex"]
    assert pb_field(field["number"], field["type"], value).hex() == payload
    assert (entry["version"], entry["src"], entry["dst"], entry["cmd_set"],
            entry["cmd_id"]) == (0x13, 0x20, 0x02, 0xFE, 0x11)


def test_curve_is_secp160r1():
    c = curve_params()
    g = (c["gx"], c["gy"])
    assert on_curve(c, g)
    assert not on_curve(c, None)
    assert ec_mul(c, c["n"], g) is None
    assert c["a"] == c["p"] - 3
    assert c["p"] == 2**160 - 2**31 - 1


def test_ecdh_public_keys_shared_secret_iv_and_temporary_key():
    c = curve_params()
    g = (c["gx"], c["gy"])
    v = VECTORS["ecdh"]
    d_c, d_d = int(v["client_private_hex"], 16), int(v["device_private_hex"], 16)
    q_c, q_d = ec_mul(c, d_c, g), ec_mul(c, d_d, g)
    assert point_bytes(q_c).hex() == v["client_public_hex"]
    assert point_bytes(q_d).hex() == v["device_public_hex"]
    assert peer_point(c, h(v["client_public_hex"])) == q_c
    assert peer_point(c, h(v["device_public_hex"])) == q_d
    s1 = shared_secret_x(c, d_c, h(v["device_public_hex"]))
    s2 = shared_secret_x(c, d_d, h(v["client_public_hex"]))
    assert s1 == s2
    assert s1.hex() == v["shared_x_hex"]
    assert hashlib.md5(s1).hexdigest() == v["iv_hex"]
    assert s1[:16].hex() == v["temporary_key_hex"]


def test_ecdh_rejects_bad_peer_points_and_ephemeral_scalars():
    c = curve_params()
    valid = h(VECTORS["ecdh"]["device_public_hex"])
    for malformed in (b"", valid[:-1], valid + b"\x00", valid + bytes(12), valid + bytes(16)):
        with pytest.raises(ValueError, match="40 bytes"):
            peer_point(c, malformed)
    off_curve = bytearray(valid)
    off_curve[-1] ^= 1
    with pytest.raises(ValueError, match="off-curve"):
        peer_point(c, bytes(off_curve))
    out_of_range = c["p"].to_bytes(20, "big") + valid[20:]
    with pytest.raises(ValueError, match="off-curve"):
        peer_point(c, out_of_range)
    for scalar in (0, c["n"], c["n"] + 1, -1):
        with pytest.raises(ValueError, match=r"1\.\.n-1"):
            shared_secret_x(c, scalar, valid)


def test_public_key_exchange_frames():
    v = VECTORS["handshake_frames"]
    ecdh = VECTORS["ecdh"]
    assert outer_frame(0, b"\x01\x00" + h(ecdh["client_public_hex"])).hex() == v["client_public_key_frame_hex"]
    ftype, body = parse_outer(h(v["device_public_key_frame_hex"]))
    assert ftype == 0 and body[0] == 0x01
    assert body[3:43].hex() == ecdh["device_public_hex"]
    assert outer_frame(0, b"\x02").hex() == v["key_info_request_frame_hex"]


def test_key_info_reply_decrypts_to_srand_and_seed_and_session_key():
    iv, temp_key, session_key = session_material()
    ki = VECTORS["key_info"]
    ftype, body = parse_outer(h(ki["device_reply_frame_hex"]))
    assert ftype == 0 and body[0] == 0x02
    plain = pkcs7_unpad(cbc_decrypt(temp_key, iv, body[1:]))
    assert plain[:16].hex() == ki["srand_hex"]
    assert plain[16:18].hex() == ki["seed_hex"]
    table = bytearray(DETAILS["session"]["key_table"]["size_bytes"])
    pos, _ = key_table_entry(plain[16:18], bytes(table))
    assert pos == ki["table_offset"]
    assert pos + 16 <= len(table) == 65280
    assert session_key.hex() == ki["session_key_hex"]


def test_key_table_seed_and_offset_bounds():
    size = DETAILS["session"]["key_table"]["size_bytes"]
    table = bytes(size)
    assert key_table_entry(b"\x0f\xff", table)[0] == size - 16
    for seed in (b"\x10\x01", b"\x00\x00", b"\xff\x00"):
        with pytest.raises(ValueError):
            key_table_entry(seed, table)
    for malformed in (b"", b"\x00", b"\x00\x01\x02"):
        with pytest.raises(ValueError, match="two bytes"):
            key_table_entry(malformed, table)
    with pytest.raises(ValueError, match="wrong size"):
        key_table_entry(b"\x00\x01", table[:-1])


@pytest.mark.parametrize(
    "vector_name,status_name,auth_name",
    [
        ("auth_v2", "v2_auth_status_request", "v2_authenticate"),
        ("auth_v3", "v3_auth_status_request", "v3_authenticate"),
        ("auth_delta_pro", "delta_pro_auth_status_request", "delta_pro_authenticate"),
    ],
)
def test_auth_vectors_have_exact_model_headers_tokens_and_crcs(
    vector_name, status_name, auth_name
):
    a = VECTORS[vector_name]
    token = hashlib.md5((a["user_id"] + a["serial"]).encode("ascii")).hexdigest().upper()
    assert len(a["serial"]) == 16
    assert token == a["token_ascii"]
    status_entry = INDEX[status_name]
    status = inner_packet(
        status_entry["version"], status_entry["src"], status_entry["dst"],
        status_entry["cmd_set"], status_entry["cmd_id"],
    )
    assert status.hex() == a["auth_status_packet_hex"]
    auth_entry = INDEX[auth_name]
    auth = inner_packet(
        auth_entry["version"], auth_entry["src"], auth_entry["dst"],
        auth_entry["cmd_set"], auth_entry["cmd_id"], token.encode("ascii"),
    )
    assert auth.hex() == a["auth_packet_hex"]
    assert auth[1] == a["version"]
    assert auth[13] == a["destination"]
    assert len(auth) == (50 if a["version"] == 0x02 else 52)
    assert crc8_smbus(auth[:4]) == auth[4]
    assert crc16_arc(auth[:-2]) == int.from_bytes(auth[-2:], "little")


def test_encrypted_v3_auth_frame_and_reply():
    iv, _, session_key = session_material()
    a = VECTORS["auth_v3"]
    auth = h(a["auth_packet_hex"])
    frame = outer_frame(1, cbc_encrypt(session_key, iv, pkcs7_pad(auth)))
    assert frame.hex() == a["auth_frame_hex"]
    _, body = parse_outer(frame)
    assert pkcs7_unpad(cbc_decrypt(session_key, iv, body)) == auth
    reply = parse_inner(h(a["auth_reply_packet_hex"]))
    assert reply["crc_ok"] and (reply["cmd_set"], reply["cmd_id"]) == (0x35, 0x86)
    assert reply["payload"] == b"\x00"


def test_encrypted_ac_on_frame():
    iv, _, session_key = session_material()
    v = VECTORS["v3_ac_on_frame"]
    packet = bytes(COMMANDS["v3_ac_output_on"]["value"])
    frame = outer_frame(1, cbc_encrypt(session_key, iv, pkcs7_pad(packet)))
    assert frame.hex() == v["frame_hex"]


def test_v3_status_report_decodes_by_field_number():
    v = VECTORS["v3_status"]
    packet = parse_inner(h(v["packet_hex"]), xor=True)
    assert (packet["src"], packet["cmd_set"], packet["cmd_id"]) == (0x02, 0xFE, 0x15)
    assert packet["version"] == 0x13 and packet["seq"][0] == v["xor_key"]
    status = V3_FIELDS["status_report"]
    fields = pb_decode(
        packet["payload"],
        varint_fields={f["number"] for f in status.values() if f["type"] != "float"},
        float_fields={f["number"] for f in status.values() if f["type"] == "float"},
    )
    for name, expected in v["expected"].items():
        got = fields[status[name]["number"]]
        if isinstance(expected, float):
            assert got == pytest.approx(expected, abs=1e-3), name
        else:
            assert got == expected, name
    on = DETAILS["v3_protobuf"]["port_state_rule"]
    ac = fields[status["ac_output_state"]["number"]]
    assert (ac & on["mask"]) in on["on_values"]


def test_protobuf_skips_unknown_wire_types_before_known_values():
    v = VECTORS["protobuf_unknown_fields"]
    fields = pb_decode(
        h(v["payload_hex"]),
        varint_fields={v["expected_varint"]["field"]},
        float_fields={v["expected_float"]["field"]},
    )
    assert set(fields) == {v["expected_varint"]["field"], v["expected_float"]["field"]}
    assert fields[v["expected_varint"]["field"]] == v["expected_varint"]["value"]
    assert fields[v["expected_float"]["field"]] == pytest.approx(
        v["expected_float"]["value"]
    )
    assert not set(v["skipped_fields"]) & set(fields)


@pytest.mark.parametrize(
    "malformed",
    [
        b"\x80",
        b"\x08\x80",
        b"\x09" + bytes(7),
        b"\x0a\x05\x00",
        b"\x0a\x80",
        b"\x0d" + bytes(3),
        b"\x80" * 9 + b"\x02",
        b"\x08" + b"\x80" * 9 + b"\x02",
        b"\x0a" + b"\x80" * 9 + b"\x02",
        b"\x08" + b"\x80" * 10,
        b"\x00\x00",
    ],
    ids=[
        "key-truncated", "value-truncated", "fixed64-truncated",
        "length-body-truncated", "length-varint-truncated", "fixed32-truncated",
        "key-overflow", "value-overflow", "length-overflow", "value-overlong",
        "field-zero",
    ],
)
def test_protobuf_rejects_truncation_and_varint_overflow(malformed):
    with pytest.raises(ValueError):
        pb_decode(malformed, varint_fields={1}, float_fields={2})


@pytest.mark.parametrize("wire", [3, 4, 6, 7])
def test_protobuf_rejects_groups_and_invalid_wire_types(wire):
    with pytest.raises(ValueError, match="wire type"):
        pb_decode(varint((1 << 3) | wire), varint_fields={1}, float_fields=set())


def test_protobuf_accepts_the_uint64_varint_boundary():
    fields = pb_decode(
        b"\x08" + b"\xff" * 9 + b"\x01",
        varint_fields={1}, float_fields=set(),
    )
    assert fields[1] == (1 << 64) - 1


def test_v2_heartbeat_offsets():
    v = VECTORS["v2_heartbeat"]
    packet = parse_inner(h(v["packet_hex"]))
    assert packet["crc_ok"] and packet["version"] == 0x02
    layout = DETAILS["v2_binary"]["power_heartbeat"]
    assert (packet["src"], packet["cmd_set"], packet["cmd_id"]) == tuple(layout["route"])
    payload = packet["payload"]
    fmt = {"uint8": "<B", "uint16": "<H"}
    for name, expected in v["expected"].items():
        field = layout["fields"][name]
        got = struct.unpack_from(fmt[field["type"]], payload, field["offset"])[0]
        assert got == expected, name


def test_serial_keyed_variant_frame():
    v = VECTORS["serial_keyed"]
    key = hashlib.md5(v["serial"].encode("ascii")).digest()
    iv = hashlib.md5(v["serial"][::-1].encode("ascii")).digest()
    assert key.hex() == v["key_hex"] and iv.hex() == v["iv_hex"]
    packet = inner_packet(0x02, 0x21, 0x35, 0x35, 0x89)
    frame = packet[:5] + cbc_encrypt(key, iv, zero_pad(packet[5:]))
    assert frame.hex() == v["frame_hex"]


def test_manufacturer_data_parses():
    v = VECTORS["advertisement"]
    data = h(v["payload_hex"])
    adv = DETAILS["advertisement"]
    assert data[0] == adv["version_byte"]
    assert data[1:17].decode("ascii") == v["serial"]
    flags = data[adv["capability_flags_offset"]]
    assert flags & 1 == v["encrypted"]
    assert (flags >> 3) & 0b111 == v["encrypt_type"]
    assert v["serial"][:4] in {row["prefix"] for row in DETAILS["serial_prefixes"]}


# --- structural pins -----------------------------------------------------------


def test_gatt_layout():
    svc = {s["uuid"]: s for s in SPEC["services"]}
    assert SERVICE in svc
    chars = {c["uuid"]: c for c in svc[SERVICE]["characteristics"]}
    assert set(chars) == {WRITE_CHAR, NOTIFY_CHAR}
    assert "notify" in chars[NOTIFY_CHAR]["properties"]
    assert "write" in chars[WRITE_CHAR]["properties"]
    assert "6e400001-b5a3-f393-e0a9-e50e24dcca9e" in svc


def test_identification_and_discovery():
    ident = SPEC["device"]["identification"]
    assert ident["manufacturer_data"]["company_id"] == COMPANY_ID == 46517
    assert ident["local_name_prefix"] == "EF-"
    methods = SPEC["device"]["discovery"]["methods"]
    assert any(m["ble"].get("manufacturer_data", {}).get("company_id") == COMPANY_ID for m in methods)
    prefixes = {row["prefix"] for row in DETAILS["serial_prefixes"]}
    assert {"R331", "R601", "R651", "P231", "PR12", "MR51", "Y711", "DCA"} <= prefixes


def test_every_variant_serial_prefix_has_one_complete_matcher_row():
    variants = SPEC["device"]["variants"]
    prefix_map = DETAILS["variant_serial_prefixes"]
    assert set(prefix_map) == {v["model"] for v in variants}
    variant_prefixes = [p for v in variants for p in prefix_map[v["model"]]]
    rows = DETAILS["serial_prefixes"]
    assert len(variant_prefixes) == len(set(variant_prefixes))
    assert set(variant_prefixes) == {row["prefix"] for row in rows}
    delta_pro = next(v for v in variants if v["model"].startswith("DELTA Pro ("))
    assert set(prefix_map[delta_pro["model"]]) == {
        "DCA", "DCC", "DCE", "DCF", "DCG", "DCJ", "DCK", "DCS", "DCT", "DCU", "Z1", "R511",
    }
    for row in rows:
        if row["model"] == "DELTA Pro":
            assert row["payload"] == "v2"
            assert row["auth_address"] == 0x32
        else:
            assert row.get("auth_address", 0x35) == 0x35
    assert next(row for row in rows if row["prefix"] == "PR12") == {
        "prefix": "PR12", "model": "DELTA 3 1000 Air (10 ms UPS)", "payload": "v3",
    }
    assert next(row for row in rows if row["prefix"] == "R511")["dc_12v_destination"] == 0x07
    for serial, expected in (("DCAZZ00000000001", "DCA"), ("Z1" + "0" * 14, "Z1")):
        matches = [row for row in rows if serial.startswith(row["prefix"])]
        assert max(matches, key=lambda row: len(row["prefix"]))["prefix"] == expected


@pytest.mark.parametrize(
    "name,destination,payload_hex",
    [
        ("v2_delta_pro_ac_output_on", 0x04, "01ffffffffffff"),
        ("v2_delta_pro_ac_output_off", 0x04, "00ffffffffffff"),
        ("v2_r511_dc_12v_output_on", 0x07, "01"),
        ("v2_r511_dc_12v_output_off", 0x07, "00"),
        ("v3_delta_pro_3_ac_high_voltage_on", 0x02, "7801"),
        ("v3_delta_pro_3_ac_high_voltage_off", 0x02, "7800"),
        ("v3_delta_pro_3_ac_low_voltage_on", 0x02, "800101"),
        ("v3_delta_pro_3_ac_low_voltage_off", 0x02, "800100"),
    ],
)
def test_model_specific_output_packets_and_crcs(name, destination, payload_hex):
    entry = INDEX[name]
    assert entry["dst"] == destination
    assert entry["payload_hex"] == payload_hex
    packet = bytes(COMMANDS[name]["value"])
    built = inner_packet(
        entry["version"], entry["src"], destination, entry["cmd_set"],
        entry["cmd_id"], h(payload_hex),
    )
    assert packet == built
    assert crc8_smbus(packet[:4]) == packet[4]
    assert crc16_arc(packet[:-2]) == int.from_bytes(packet[-2:], "little")


def test_generic_output_commands_exclude_model_specific_routes():
    delta_pro = "DELTA Pro (V2, auth address 0x32)"
    delta_pro_3 = "DELTA Pro 3 (V3 protobuf)"
    delta_3_1500 = "DELTA 3 1500 (V2 binary)"
    assert set(DETAILS["variant_serial_prefixes"][delta_3_1500]) == {"D361", "D365"}
    for name in ("v2_ac_output_on", "v2_ac_output_off"):
        assert delta_pro not in INDEX[name]["models"]
        assert delta_3_1500 in INDEX[name]["models"]
        assert INDEX[name]["dst"] == 0x05
        # DELTA 2 Max overrides the AC destination (ha-ef-ble delta2_max.py).
        assert set(INDEX[name]["exclude_serial_prefixes"]) == {"R351", "R354"}
    for name in ("v2_dc_12v_output_on", "v2_dc_12v_output_off"):
        assert "R511" in INDEX[name]["exclude_serial_prefixes"]
        assert delta_3_1500 in INDEX[name]["models"]
        assert INDEX[name]["dst"] == 0x05
    for name in ("v3_ac_output_on", "v3_ac_output_off"):
        assert delta_pro_3 not in INDEX[name]["models"]
        assert delta_3_1500 not in INDEX[name]["models"]
        assert set(INDEX[name]["exclude_serial_prefixes"]) == {"D361", "D365"}
    for name in INDEX:
        if name.startswith("v2_delta_pro_ac_"):
            assert INDEX[name]["models"] == [delta_pro]
        elif name.startswith("v2_delta_2_max_ac_"):
            assert INDEX[name]["serial_prefixes"] == ["R351", "R354"]
            assert INDEX[name]["dst"] == 0x04
        elif name.startswith("v2_r511_dc_12v_"):
            assert INDEX[name]["serial_prefixes"] == ["R511"]
        elif name.startswith("v3_delta_pro_3_ac_"):
            assert INDEX[name]["models"] == [delta_pro_3]


def test_phone_direct_scope_and_identify_only():
    device = SPEC["device"]
    assert device["manufacturer_status"] == "active"
    assert device["integration"] == "identify_only"
    assert device["testing"]["status"] == "untested"
    assert "entities" not in SPEC
    assert device["pairing"]["security_mode"] == "app_layer"
    assert device["safety_advisory"]["severity"] in ("warning", "danger")


def test_auth_declares_user_id_and_serial_inputs_for_every_variant():
    methods = SPEC["device"]["setup"]["methods"]
    issued = {n for m in methods for n in (m.get("issues_credentials") or {})}
    assert issued == {"user_id"}
    for name in ("v2_authenticate", "v3_authenticate", "delta_pro_authenticate"):
        parameters = COMMANDS[name]["parameters"]
        assert parameters["user_id"]["source"] == "credential:user_id"
        assert parameters["serial"]["min_length"] == 16
        assert parameters["serial"]["max_length"] == 16
        assert parameters["auth_token"]["source"] == "credential:user_id"
        assert "user_id" in parameters["auth_token"]["description"]
        assert "serial" in parameters["auth_token"]["description"]


def test_power_switching_names_the_front_panel():
    names = [name for name in COMMANDS if "_ac_" in name or name == "v3_power_off"]
    assert len(names) == 13
    for name in names:
        cmd = COMMANDS[name]
        assert not cmd.get("advanced"), name
        assert "front panel" in cmd["notes"].lower(), name


def test_every_wire_command_is_reported():
    for name, cmd in COMMANDS.items():
        assert cmd["verification"] in ("reported", "hypothesis"), name


def test_firmware_update_block_marks_its_unknowns():
    feature = next(f for f in SPEC["features"] if f["type"] == "firmware_update")
    dfu = feature["dfu"]
    # "custom" is the Wi-Fi module flow read from the vendor app; "unknown" is
    # main-controller, battery and inverter firmware.
    assert dfu["mechanisms"] == ["custom", "unknown"]
    assert dfu["image"]["source"] == "vendor_cloud"
    assert dfu["verification"] == "reported"
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["enter"]["how"] == "unknown"
    assert dfu["recovery"]["interrupted"] == "unknown"


def test_key_table_is_not_carried():
    """The vendor's 65,280-byte table is a constant from the app; the spec
    describes its shape and indexing and must not embed it."""
    text = SPEC_PATH.read_text(encoding="utf-8")
    assert "key_table" in DETAILS["session"]
    longest = max(len(tok) for tok in text.replace('"', " ").split())
    assert longest < 600


# Which clients send each generic command, from rabits/ha-ef-ble@4c410ec0
# eflib/devices: Delta2Base (DELTA 2 family, and DELTA 3 1500 via delta2_plus)
# alone sends V2 USB; DELTA Pro Ultra (dpu.py, Y711) sends none of the
# generic V3 settings fields; only river3.py and _delta3_base.py send
# cfg_power_off.
DELTA_2 = "DELTA 2 family (V2 binary)"
DELTA_3_1500 = "DELTA 3 1500 (V2 binary)"
RIVER_3 = "RIVER 3 family (V3 protobuf)"
DELTA_3 = "DELTA 3 family (V3 protobuf)"
DELTA_PRO_3 = "DELTA Pro 3 (V3 protobuf)"
DELTA_PRO_ULTRA = "DELTA Pro Ultra (V3 protobuf, own messages)"
EXPECTED_SCOPE = {
    "v2_usb_output_on": {DELTA_2, DELTA_3_1500},
    "v2_usb_output_off": {DELTA_2, DELTA_3_1500},
    "v3_dc_12v_output_on": {RIVER_3, DELTA_3, DELTA_PRO_3},
    "v3_dc_12v_output_off": {RIVER_3, DELTA_3, DELTA_PRO_3},
    "v3_usb_output_on": {DELTA_3, DELTA_PRO_3},
    "v3_usb_output_off": {DELTA_3, DELTA_PRO_3},
    "v3_set_max_charge_soc": {RIVER_3, DELTA_3, DELTA_PRO_3},
    "v3_set_min_discharge_soc": {RIVER_3, DELTA_3, DELTA_PRO_3},
    "v3_power_off": {RIVER_3, DELTA_3},
}


@pytest.mark.parametrize("name", sorted(EXPECTED_SCOPE))
def test_generic_commands_are_scoped_to_the_clients_that_send_them(name):
    models = set(INDEX[name]["models"])
    assert models == EXPECTED_SCOPE[name]
    assert DELTA_PRO_ULTRA not in models
    assert models <= set(DETAILS["variant_serial_prefixes"])


def _commands_for_serial(serial: str) -> set[str]:
    """Transcribe the index's scoping: models, serial_prefixes, excludes."""
    rows = DETAILS["serial_prefixes"]
    prefix = max((r for r in rows if serial.startswith(r["prefix"])), key=lambda r: len(r["prefix"]))["prefix"]
    model = next(m for m, prefixes in DETAILS["variant_serial_prefixes"].items() if prefix in prefixes)
    chosen = set()
    for name, entry in INDEX.items():
        if "serial_prefixes" in entry and prefix not in entry["serial_prefixes"]:
            continue
        if "models" in entry and model not in entry["models"]:
            continue
        if prefix in entry.get("exclude_serial_prefixes", []):
            continue
        chosen.add(name)
    return chosen


def test_delta_2_max_ac_goes_to_destination_0x04():
    for serial in ("R351ZZ0000000001", "R354ZZ0000000001"):
        chosen = _commands_for_serial(serial)
        assert {"v2_delta_2_max_ac_output_on", "v2_delta_2_max_ac_output_off"} <= chosen
        assert not chosen & {"v2_ac_output_on", "v2_ac_output_off",
                             "v2_delta_pro_ac_output_on", "v2_delta_pro_ac_output_off"}
    plain = _commands_for_serial("R331ZZ0000000001")
    assert "v2_ac_output_on" in plain and "v2_delta_2_max_ac_output_on" not in plain
    on = inner_packet(0x02, 0x21, 0x04, 0x20, 0x42, h("01ffffffffffff"))
    off = inner_packet(0x02, 0x21, 0x04, 0x20, 0x42, h("00ffffffffffff"))
    assert on[-2:] == bytes([0x3A, 0xD4]) and off[-2:] == bytes([0x2A, 0x14])
    assert bytes(COMMANDS["v2_delta_2_max_ac_output_on"]["value"]) == on
    assert bytes(COMMANDS["v2_delta_2_max_ac_output_off"]["value"]) == off
