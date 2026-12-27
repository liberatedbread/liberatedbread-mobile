"""Independent checks of the Crownstone (bluenet protocol v5) spec.

The spec is read with PyYAML; the packet builders, the AES-CTR envelope and the
service-data parser below are transcribed from the published bluenet protocol
description and use only the standard library plus ``cryptography`` for the
AES block cipher. No Crownstone library, project helper, hardware, sphere key
or capture is involved: every key and nonce is the spec's synthetic vector.
"""

from __future__ import annotations

import struct
from pathlib import Path

import pytest
import yaml

SPEC_PATH = Path(__file__).resolve().parent.parent / "device-specs/devices/crownstone-ble.yaml"

CONTROL_UUID = "24f0000c-7d10-4805-bfc1-7663a01c3bff"
RECOVERY_UUID = "24f00009-7d10-4805-bfc1-7663a01c3bff"
PROTOCOL = 5
VALIDATION = 0xCAFEBABE
SERVICE_DATA_VALIDATION = 0xFA


@pytest.fixture(scope="module")
def spec() -> dict:
    with SPEC_PATH.open(encoding="utf-8") as handle:
        return yaml.safe_load(handle)


@pytest.fixture(scope="module")
def vectors(spec) -> dict:
    return spec["protocol_details"]["test_vectors"]


def _aes():
    ciphers = pytest.importorskip("cryptography.hazmat.primitives.ciphers")
    return ciphers.Cipher, ciphers.algorithms, ciphers.modes


def ecb_encrypt(key: bytes, block: bytes) -> bytes:
    cipher, algorithms, modes = _aes()
    enc = cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return enc.update(block) + enc.finalize()


def ecb_decrypt(key: bytes, block: bytes) -> bytes:
    cipher, algorithms, modes = _aes()
    dec = cipher(algorithms.AES(key), modes.ECB()).decryptor()
    return dec.update(block) + dec.finalize()


def ctr_keystream(key: bytes, iv: bytes, length: int) -> bytes:
    """Counter = IV as a 128-bit big-endian integer, +1 per block, built by hand."""
    start = int.from_bytes(iv, "big")
    out = b""
    block = 0
    while len(out) < length:
        counter = ((start + block) % (1 << 128)).to_bytes(16, "big")
        out += ecb_encrypt(key, counter)
        block += 1
    return out[:length]


def build_iv(packet_nonce: bytes, session_nonce: bytes) -> bytes:
    assert len(packet_nonce) == 3 and len(session_nonce) == 5
    return packet_nonce + session_nonce + bytes(8)


def seal(key, level, packet_nonce, session_nonce, validation_key, message) -> bytes:
    plain = validation_key + message
    plain += bytes(-len(plain) % 16)
    stream = ctr_keystream(key, build_iv(packet_nonce, session_nonce), len(plain))
    return packet_nonce + bytes([level]) + bytes(a ^ b for a, b in zip(plain, stream, strict=True))


def open_envelope(keys_by_level, session_nonce, validation_key, frame) -> tuple[int, bytes]:
    assert len(frame) >= 20 and (len(frame) - 4) % 16 == 0
    nonce, level, body = frame[:3], frame[3], frame[4:]
    stream = ctr_keystream(keys_by_level[level], build_iv(nonce, session_nonce), len(body))
    plain = bytes(a ^ b for a, b in zip(body, stream, strict=True))
    assert plain[:4] == validation_key, "validation key mismatch: wrong key or session"
    return level, plain[4:]


def control(command_type: int, payload: bytes = b"") -> bytes:
    return struct.pack("<BHH", PROTOCOL, command_type, len(payload)) + payload


def state_get(state_type: int) -> bytes:
    return control(2, struct.pack("<HHBB", state_type, 0, 0, 0))


def parse_result(message: bytes) -> dict:
    protocol, ctype, code, size = struct.unpack_from("<BHHH", message)
    payload = message[7 : 7 + size]
    assert len(payload) == size
    return {"protocol": protocol, "type": ctype, "code": code, "payload": payload}


def switch_state(raw: int) -> tuple[bool, int]:
    return bool(raw & 0x80), raw & 0x7F


def characteristic(spec, uuid):
    for service in spec["services"]:
        for char in service.get("characteristics", []):
            if char["uuid"] == uuid:
                return char
    raise KeyError(uuid)


def keys(vectors) -> dict:
    k = vectors["keys"]
    return {name.removesuffix("_hex"): bytes.fromhex(value) for name, value in k.items()}


# --- session data ---------------------------------------------------------


def test_plaintext_session_data_layout(vectors):
    raw = bytes.fromhex(vectors["session_data"]["plaintext_hex"])
    assert len(raw) == 10
    assert raw[0] == PROTOCOL
    assert raw[1:6].hex() == "1122334455"
    assert raw[6:10].hex() == "a1b2c3d4"


@pytest.mark.parametrize("key_name, field", [("basic", "legacy_block_basic_ecb_hex"), ("setup_session", "legacy_block_setup_ecb_hex")])
def test_legacy_session_block(vectors, key_name, field):
    sd = vectors["session_data"]
    plain = bytes.fromhex(sd["legacy_block_plain_hex"])
    assert struct.unpack_from("<I", plain)[0] == VALIDATION
    assert plain[4:14] == bytes.fromhex(sd["plaintext_hex"])
    assert plain[14:] == b"\x00\x00"
    key = keys(vectors)[key_name]
    assert ecb_encrypt(key, plain).hex() == sd[field]
    assert ecb_decrypt(key, bytes.fromhex(sd[field])) == plain


# --- envelope -------------------------------------------------------------


LEVELS = {"admin": 0, "member": 1, "basic": 2, "setup_session": 100}


def test_envelopes_seal_and_open(vectors):
    k = keys(vectors)
    by_level = {LEVELS[name]: key for name, key in k.items() if name in LEVELS}
    sd = bytes.fromhex(vectors["session_data"]["plaintext_hex"])
    session_nonce, validation_key = sd[1:6], sd[6:10]
    for env in vectors["envelopes"]:
        nonce = bytes.fromhex(env["packet_nonce_hex"])
        assert build_iv(nonce, session_nonce).hex() == env["iv_hex"]
        message = bytes.fromhex(env["message_hex"])
        frame = seal(k[env["key"]], LEVELS[env["key"]], nonce, session_nonce, validation_key, message)
        assert frame.hex() == env["frame_hex"], env["name"]
        level, plain = open_envelope(by_level, session_nonce, validation_key, frame)
        assert level == LEVELS[env["key"]]
        assert plain[: len(message)] == message
        assert not any(plain[len(message):])


def test_wrong_key_fails_validation(vectors):
    k = keys(vectors)
    sd = bytes.fromhex(vectors["session_data"]["plaintext_hex"])
    frame = bytes.fromhex(vectors["envelopes"][0]["frame_hex"])
    with pytest.raises(AssertionError):
        open_envelope({1: k["basic"]}, sd[1:6], sd[6:10], frame)


def test_power_result_decodes(vectors):
    env = next(e for e in vectors["envelopes"] if "expected_power_mw" in e)
    result = parse_result(bytes.fromhex(env["message_hex"]))
    assert result["type"] == 2 and result["code"] == 0
    state_type, ident, persistence, _ = struct.unpack_from("<HHBB", result["payload"])
    assert (state_type, ident, persistence) == (131, 0, 0)
    (power_mw,) = struct.unpack_from("<i", result["payload"], 6)
    assert power_mw == env["expected_power_mw"]
    # Two CTR blocks: the test exercises the per-block counter.
    assert len(bytes.fromhex(env["frame_hex"])) == 4 + 32


# --- control packets ------------------------------------------------------


def test_fixed_commands_match_the_packet_builder(spec):
    cmds = characteristic(spec, CONTROL_UUID)["commands"]
    expected = {
        "switch_on": control(20, bytes([100])),
        "switch_off": control(20, bytes([0])),
        "toggle": control(20, bytes([253])),
        "get_switch_state": state_get(129),
        "get_energy_used": state_get(130),
        "get_power_usage": state_get(131),
        "get_chip_temperature": state_get(135),
        "get_error_bitmask": state_get(139),
        "reboot": control(10),
        "goto_dfu": control(11),
        "factory_reset": control(1, struct.pack("<I", 0xDEADBEEF)),
    }
    for name, packet in expected.items():
        assert bytes(cmds[name]["value"]) == packet, name


def test_templates_match_the_packet_builder(spec):
    cmds = characteristic(spec, CONTROL_UUID)["commands"]
    fixed = {"set_switch": (20, 1), "set_time": (30, 4), "allow_dimming": (40, 1), "lock_switch": (41, 1), "reset_errors": (32, 4)}
    for name, (ctype, size) in fixed.items():
        template = cmds[name]["template"]
        assert bytes(template[:5]) == struct.pack("<BHH", PROTOCOL, ctype, size), name
        assert isinstance(template[5], str) and len(template) == 6


def test_vector_messages_are_the_declared_commands(spec, vectors):
    cmds = characteristic(spec, CONTROL_UUID)["commands"]
    by_name = {e["name"]: bytes.fromhex(e["message_hex"]) for e in vectors["envelopes"]}
    assert by_name["switch_on at member level"] == bytes(cmds["switch_on"]["value"])
    assert by_name["get_power_usage at admin level"] == bytes(cmds["get_power_usage"]["value"])
    assert by_name["switch_off in setup mode with the setup session key"] == bytes(cmds["switch_off"]["value"])


def test_only_locking_and_destructive_commands_are_advanced(spec):
    cmds = characteristic(spec, CONTROL_UUID)["commands"]
    for name in ("allow_dimming", "lock_switch", "reset_errors", "factory_reset", "goto_dfu"):
        assert cmds[name].get("advanced") is True, name
        assert cmds[name].get("advanced_reason"), name
    # Switching is what the plug is for.
    for name in ("switch_on", "set_switch", "toggle"):
        assert not cmds[name].get("advanced"), name
        assert cmds[name].get("notes"), name
    assert not cmds["switch_off"].get("advanced")
    assert "advanced_reason" not in cmds["switch_off"]
    # The lock blocks Off too and persists, so its reason must say how to undo it.
    assert "lock 0" in cmds["lock_switch"]["advanced_reason"]
    for name in ("get_switch_state", "get_power_usage", "get_energy_used"):
        assert not cmds[name].get("advanced"), name


def test_recovery_code_is_little_endian_deadbeef(spec):
    cmd = characteristic(spec, RECOVERY_UUID)["commands"]["recovery_reset"]
    assert bytes(cmd["value"]) == struct.pack("<I", 0xDEADBEEF)
    assert cmd["advanced"] is True
    assert spec["protocol_details"]["recovery"]["window_ms"] == 60000


def test_setup_packet_is_contiguous(spec):
    setup = spec["protocol_details"]["setup_packet"]
    offset = 0
    for field in setup["fields"]:
        assert field["offset"] == offset, field["name"]
        offset += field["length"]
    assert offset == setup["payload_length"] == 2 + 8 * 16 + 16 + 2 + 2


# --- advertisement --------------------------------------------------------


def test_switch_state_relay_is_the_top_bit():
    assert switch_state(0x80) == (True, 0)
    assert switch_state(0x64) == (False, 100)
    assert switch_state(0xE4) == (True, 100)


def test_normal_mode_service_data(vectors):
    sd = vectors["service_data"]
    raw = bytes.fromhex(sd["normal_mode_hex"])
    assert len(raw) == 18 and raw[0] == 7
    key = keys(vectors)["service_data"]
    block = ecb_decrypt(key, raw[2:])
    assert block.hex() == sd["normal_mode_decrypted_block_hex"]
    assert ecb_encrypt(key, block) == raw[2:]
    (data_type, stone_id, sw, flags, temp, pf, power, energy, ts, extra, check) = struct.unpack(
        "<BBBBbbhiHBB", block
    )
    exp = sd["expected"]
    assert data_type == 0 and check == SERVICE_DATA_VALIDATION == exp["validation"]
    assert raw[1] == exp["device_type"]
    assert stone_id == exp["stone_id"]
    assert switch_state(sw) == (exp["relay_on"], exp["dimmer_percent"])
    assert bool(flags & 0x10) is exp["time_set"]
    assert temp == exp["chip_temperature_c"]
    assert pf / 127 == pytest.approx(exp["power_factor"])
    assert power / 8 == pytest.approx(exp["real_power_w"])
    assert energy * 64 == exp["energy_j"]
    assert ts == exp["partial_timestamp"]
    assert extra & 1 == 1


def test_setup_mode_service_data(vectors):
    sd = vectors["service_data"]
    raw = bytes.fromhex(sd["setup_mode_hex"])
    assert len(raw) == 18 and raw[0] == 6
    device_type, data_type, sw, _flags, temp, _pf, power, errors, counter = struct.unpack_from(
        "<BBBBbbhIB", raw, 1
    )
    exp = sd["setup_expected"]
    assert data_type == 0
    assert device_type == exp["device_type"]
    assert switch_state(sw)[0] is exp["relay_on"]
    assert temp == exp["chip_temperature_c"]
    assert power / 8 == exp["real_power_w"]
    assert errors == exp["error_bitmask"]
    assert counter == exp["counter"]


def test_ibeacon_address_rule(spec):
    """Last written octet (addr[0], the LSB) changed by one, wrapping inside
    that octet: +1 in the pinned firmware, -1 per upstream prose."""

    def ibeacon_address(mac: str, delta: int) -> str:
        octets = mac.split(":")
        octets[-1] = f"{(int(octets[-1], 16) + delta) % 256:02x}"
        return ":".join(octets)

    # Pinned firmware: addr[0] += 1 on the little-endian Nordic address array.
    assert ibeacon_address("aa:bb:cc:dd:ee:ff", +1) == "aa:bb:cc:dd:ee:00"
    assert ibeacon_address("00:00:5e:00:53:01", +1) == "00:00:5e:00:53:02"
    # Upstream prose: subtract one.
    assert ibeacon_address("00:00:5e:00:53:00", -1) == "00:00:5e:00:53:ff"
    rule = spec["protocol_details"]["advertisement"]["ibeacon_address"]
    assert "LAST octet" in rule and "aa:bb:cc:dd:ee:00" in rule
    assert "most significant" not in rule


def test_set_switch_is_a_percentage_and_set_time_warns(spec):
    cmds = characteristic(spec, CONTROL_UUID)["commands"]
    value = cmds["set_switch"]["parameters"]["value"]
    assert (value["min"], value["max"], value["unit"]) == (0, 100, "%")
    # The special values keep their own commands.
    assert bytes(cmds["toggle"]["value"])[-1] == 253
    assert "behaviour-driven" in cmds["set_time"]["description"]


def test_service_data_matcher_limitation_is_recorded(spec):
    (method,) = [m for m in spec["device"]["discovery"]["methods"] if m["type"] == "ble_scan"]
    assert "service data" in method["notes"] and "never match" in method["notes"]
    evolution = (Path(__file__).resolve().parents[1] / "docs/contributing/spec-evolution.md").read_text()
    assert "crownstone-ble" in evolution
