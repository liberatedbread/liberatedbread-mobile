#!/usr/bin/env python3
"""Independent checks of the GE Cync Telink BLE mesh spec (stdlib + yaml only).

AES-128 is implemented here from FIPS-197 and checked against the standard's
Appendix C.1 vector. On top of it the test transcribes the rules the spec
states in protocol_details (the byte-reversed Telink AES "TE", the login
proof and session key, the command MAC and keystream, the notification
keystream and MAC) and rebuilds every invented vector from them. It imports
none of this repository's code and no third-party crypto library.
"""

from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/ge-cync-ble-mesh.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]
VECTORS = DETAILS["test_vectors"]

SERVICE = "00010203-0405-0607-0809-0a0b0c0d1910"
NOTIFY = "00010203-0405-0607-0809-0a0b0c0d1911"
COMMAND = "00010203-0405-0607-0809-0a0b0c0d1912"
OTA = "00010203-0405-0607-0809-0a0b0c0d1913"
PAIR = "00010203-0405-0607-0809-0a0b0c0d1914"
VENDOR = 0x0211


# --- AES-128 (FIPS-197) ---------------------------------------------------


def _xtime(a):
    return ((a << 1) ^ 0x1B) & 0xFF if a & 0x80 else a << 1


def _gmul(a, b):
    out = 0
    while b:
        if b & 1:
            out ^= a
        a = _xtime(a)
        b >>= 1
    return out


def _build_sbox():
    sbox = []
    for x in range(256):
        inv = 0 if x == 0 else next(y for y in range(1, 256) if _gmul(x, y) == 1)
        s = inv
        for shift in range(1, 5):
            s ^= ((inv << shift) | (inv >> (8 - shift))) & 0xFF
        sbox.append(s ^ 0x63)
    return sbox


SBOX = _build_sbox()


def _key_schedule(key):
    words = [list(key[i : i + 4]) for i in range(0, 16, 4)]
    rcon = 1
    for i in range(4, 44):
        temp = list(words[i - 1])
        if i % 4 == 0:
            temp = [SBOX[b] for b in temp[1:] + temp[:1]]
            temp[0] ^= rcon
            rcon = _xtime(rcon)
        words.append([a ^ b for a, b in zip(words[i - 4], temp, strict=True)])
    return [sum(words[4 * r : 4 * r + 4], []) for r in range(11)]


def aes128_encrypt(key, block):
    assert len(key) == 16 and len(block) == 16
    round_keys = _key_schedule(bytes(key))
    state = [a ^ b for a, b in zip(block, round_keys[0], strict=True)]
    for rnd in range(1, 11):
        state = [SBOX[b] for b in state]
        # Column-major state: byte i is row i % 4, column i // 4.
        state = [state[(i + 4 * (i % 4)) % 16] for i in range(16)]
        if rnd != 10:
            mixed = []
            for c in range(4):
                col = state[4 * c : 4 * c + 4]
                mixed += [
                    _gmul(col[r], 2)
                    ^ _gmul(col[(r + 1) % 4], 3)
                    ^ col[(r + 2) % 4]
                    ^ col[(r + 3) % 4]
                    for r in range(4)
                ]
            state = mixed
        state = [a ^ b for a, b in zip(state, round_keys[rnd], strict=True)]
    return bytes(state)


def test_aes_matches_fips197_appendix_c1():
    key = bytes(range(16))
    plaintext = bytes.fromhex("00112233445566778899aabbccddeeff")
    assert aes128_encrypt(key, plaintext).hex() == "69c4e0d86a7b0430d8cdb78070b4c55a"


def test_aes_matches_fips197_appendix_b():
    key = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
    plaintext = bytes.fromhex("3243f6a8885a308d313198a2e0370734")
    assert aes128_encrypt(key, plaintext).hex() == "3925841d02dc09fbdc118597196a0b32"


# --- The spec's rules, transcribed -----------------------------------------


def te(key, data):
    """protocol_details.telink_aes: reverse key, data and output; zero-pad."""
    key = bytes(key).ljust(16, b"\x00")
    data = bytes(data).ljust(16, b"\x00")
    return aes128_encrypt(key[::-1], data[::-1])[::-1]


def xor(a, b):
    return bytes(x ^ y for x, y in zip(a, b, strict=False))


def np_bytes(name, password):
    return xor(name.encode().ljust(16, b"\x00"), password.encode().ljust(16, b"\x00"))


def address_bytes(mac):
    return bytes.fromhex(mac.replace(":", ""))[::-1]


def session_key():
    np = np_bytes(VECTORS["mesh_name"], VECTORS["mesh_password"])
    r_c = bytes.fromhex(VECTORS["client_random_hex"])
    r_d = bytes.fromhex(VECTORS["device_random_hex"])
    return te(np, r_c + r_d)


def encrypt_command(sk, mac, plain):
    p = bytearray(plain)
    a = address_bytes(mac)
    auth = a[0:4] + b"\x01" + bytes(p[0:3]) + b"\x0f"
    mac_block = te(sk, xor(te(sk, auth), bytes(p[5:20]) + b"\x00"))
    p[3:5] = mac_block[0:2]
    keystream = te(sk, b"\x00" + a[0:4] + b"\x01" + bytes(p[0:3]))
    p[5:20] = xor(p[5:20], keystream[0:15])
    return bytes(p)


def decrypt_notification(sk, mac, wire):
    a = address_bytes(mac)
    nonce = a[0:3] + wire[0:3] + wire[3:5]
    keystream = te(sk, b"\x00" + nonce)
    body = xor(wire[7:], keystream)
    length = len(wire) - 7
    check = te(sk, xor(te(sk, nonce + bytes([length])), body.ljust(16, b"\x00")))
    return wire[0:7] + body, check[0:2] == wire[5:7]


def accept_notification(sk, mac, wire):
    plain, mac_ok = decrypt_notification(sk, mac, wire)
    return plain if mac_ok else None


def plain_command(sequence, inner):
    packet = bytearray(20)
    packet[0:3] = sequence.to_bytes(3, "little")
    packet[5 : 5 + len(inner)] = inner
    return bytes(packet)


def commands():
    for service in SPEC["services"]:
        for char in service["characteristics"]:
            if char["uuid"] == COMMAND:
                return char["commands"]
    raise AssertionError("command characteristic missing")


def render(name, **values):
    """Build a command's plaintext inner payload from its declared template."""
    cmd = commands()[name]
    params = cmd.get("parameters", {})
    out = bytearray()
    for item in cmd["template"]:
        if isinstance(item, int):
            out.append(item)
            continue
        key = item.strip("{}")
        spec = params[key]
        value = values[key]
        if "min" in spec:
            assert spec["min"] <= value <= spec["max"], (name, key, value)
        width = 2 if spec["type"] == "uint16" else 1
        out += value.to_bytes(width, spec.get("endianness", "little"))
    return bytes(out)


# --- Login and session key -------------------------------------------------


def test_name_password_xor():
    np = np_bytes(VECTORS["mesh_name"], VECTORS["mesh_password"])
    assert np.hex() == VECTORS["np_hex"]


def test_login_write_is_rebuilt_from_the_stated_rule():
    np = np_bytes(VECTORS["mesh_name"], VECTORS["mesh_password"])
    r_c = bytes.fromhex(VECTORS["client_random_hex"])
    proof = te(r_c + bytes(8), np)[0:8]
    packet = b"\x0c" + r_c + proof
    assert len(packet) == 17
    assert packet.hex() == VECTORS["login_write_hex"]


def test_login_reply_carries_the_device_random():
    reply = bytes.fromhex(VECTORS["login_reply_hex"])
    assert reply[0] == 0x0D
    assert reply[1:9].hex() == VECTORS["device_random_hex"]
    assert set(DETAILS["login"]["reply"]) >= {0x0D, 0x0E}


def test_session_key():
    assert session_key().hex() == VECTORS["session_key_hex"]


def test_wrong_password_gives_a_different_proof():
    r_c = bytes.fromhex(VECTORS["client_random_hex"])
    good = te(r_c, np_bytes(VECTORS["mesh_name"], VECTORS["mesh_password"]))[0:8]
    bad = te(r_c, np_bytes(VECTORS["mesh_name"], "246814"))[0:8]
    assert good != bad


def test_byte_reversal_is_load_bearing():
    """Plain AES-ECB without the reversals must not reproduce the key."""
    np = np_bytes(VECTORS["mesh_name"], VECTORS["mesh_password"])
    r = bytes.fromhex(VECTORS["client_random_hex"] + VECTORS["device_random_hex"])
    assert aes128_encrypt(np, r).hex() != VECTORS["session_key_hex"]


# --- Commands --------------------------------------------------------------

COMMAND_INPUTS = {
    "power_on": ("power_on", {}),
    "power_off": ("power_off", {}),
    "set_brightness_50": ("set_brightness", {"brightness": 50}),
    "set_color_temperature_30": ("set_color_temperature", {"color_temp": 30}),
    "set_rgb_ff8000": ("set_rgb", {"red": 0xFF, "green": 0x80, "blue": 0x00}),
    "query_status_all": ("query_status", {}),
    "group_3_off": ("power_off", {}),
}


@pytest.mark.parametrize("vector_name", sorted(VECTORS["commands"]))
def test_command_plaintext_comes_from_the_declared_template(vector_name):
    vector = VECTORS["commands"][vector_name]
    command, values = COMMAND_INPUTS[vector_name]
    inner = render(command, node_address=vector["destination"], **values)
    plain = plain_command(vector["sequence"], inner)
    assert plain.hex() == vector["plain_hex"]
    assert plain[8:10] == VENDOR.to_bytes(2, "little")


@pytest.mark.parametrize("vector_name", sorted(VECTORS["commands"]))
def test_command_encryption(vector_name):
    vector = VECTORS["commands"][vector_name]
    wire = encrypt_command(
        session_key(), VECTORS["connected_mac"], bytes.fromhex(vector["plain_hex"])
    )
    assert len(wire) == 20
    assert wire.hex() == vector["wire_hex"]
    assert wire[0:3] == bytes.fromhex(vector["plain_hex"])[0:3], "sequence stays in clear"


def test_nonce_uses_the_connected_node_address():
    vector = VECTORS["commands"]["power_on"]
    plain = bytes.fromhex(vector["plain_hex"])
    other = encrypt_command(session_key(), "00:00:5e:00:53:2b", plain)
    assert other.hex() != vector["wire_hex"]


# --- Notifications ---------------------------------------------------------


def test_notification_decrypts_and_its_mac_checks():
    vector = VECTORS["notification_dc"]
    plain = accept_notification(
        session_key(), VECTORS["connected_mac"], bytes.fromhex(vector["wire_hex"])
    )
    assert plain is not None
    assert plain.hex() == vector["plain_hex"]


def test_tampered_notification_is_dropped_before_status_acceptance():
    wire = bytearray.fromhex(VECTORS["notification_dc"]["wire_hex"])
    wire[12] ^= 0x01
    _, mac_ok = decrypt_notification(session_key(), VECTORS["connected_mac"], bytes(wire))
    assert not mac_ok
    assert accept_notification(session_key(), VECTORS["connected_mac"], bytes(wire)) is None
    mac_check = DETAILS["packet_crypto"]["notification"]["mac_check"]
    assert "MUST verify" in mac_check
    assert "without parsing" in mac_check


def parse_dc(plain):
    assert plain[7] == 0xDC
    records = []
    for offset in (10, 14):
        node, online, level, colour = plain[offset : offset + 4]
        if online == 0:
            continue
        record = {"node": node, "online": online}
        if level & 0x80:
            record.update(
                rgb_mode=True,
                brightness=level & 0x7F,
                red=((colour & 0xE0) >> 5) * 255 // 7,
                green=((colour & 0x1C) >> 2) * 255 // 7,
                blue=(colour & 0x03) * 255 // 3,
            )
        else:
            record.update(rgb_mode=False, brightness=level, color_temp=colour)
        records.append(record)
    return records


def test_status_report_records():
    plain = bytes.fromhex(VECTORS["notification_dc"]["plain_hex"])
    assert int.from_bytes(plain[3:5], "little") == 7, "source address, little-endian"
    assert parse_dc(plain) == VECTORS["notification_dc"]["records"]


def test_format_block_offsets_match_the_status_layout():
    for service in SPEC["services"]:
        for char in service["characteristics"]:
            if char["uuid"] == NOTIFY:
                assert char["format_match"] == {**char["format_match"], "offset": 7, "value": 0xDC}
                offsets = [f["offset"] for f in char["format"]]
                assert offsets == list(range(10, 18))
                return
    raise AssertionError("notify characteristic missing")


# --- Structural facts ------------------------------------------------------


def test_gatt_layout():
    services = {s["uuid"]: s for s in SPEC["services"]}
    assert list(services) == [SERVICE]
    chars = {c["uuid"] for c in services[SERVICE]["characteristics"]}
    assert chars == {NOTIFY, COMMAND, OTA, PAIR}


def test_initialization_order_is_login_then_status():
    steps = SPEC["initialization"]
    assert steps[0]["characteristic"] == PAIR
    assert steps[1] == {**steps[1], "characteristic": NOTIFY, "subscribe": True}
    assert steps[2]["characteristic"] == NOTIFY and steps[2]["write"] == [0x01]


def test_every_command_carries_vendor_and_destination_from_the_credential():
    for name, cmd in commands().items():
        template = cmd["template"]
        assert template[0] == "{node_address}", name
        assert template[2:4] == [0x11, 0x02], name
        assert cmd["parameters"]["node_address"]["source"] == "credential:node_address"
        assert cmd["verification"] == "reported"


def test_opcodes():
    expected = {
        "power_on": [0xD0, 0x01],
        "power_off": [0xD0, 0x00],
        "set_brightness": [0xD2],
        "set_color_temperature": [0xE2, 0x05],
        "set_rgb": [0xE2, 0x04],
        "query_status": [0xDA],
    }
    for name, prefix in expected.items():
        template = commands()[name]["template"]
        assert [template[1]] + template[4 : 4 + len(prefix) - 1] == prefix, name


def test_status_fields():
    device = SPEC["device"]
    assert device["manufacturer_status"] == "active"
    assert device["testing"]["status"] == "untested"
    assert device["integration"] == "identify_only"
    assert SPEC["protocol_handler"] == "telink_mesh"
    dfu = SPEC["features"][0]["dfu"]
    assert SPEC["features"][0]["type"] == "firmware_update"
    assert dfu["mechanisms"] == ["telink_ota"]
    assert dfu["image"]["signing"] == "unknown"
    assert dfu["enter"]["how"] == "in_place"


def test_credentials_are_owner_supplied():
    expected = {"mesh_name", "mesh_password", "ble_address", "device_type", "node_address"}
    issued = SPEC["device"]["setup"]["methods"][0]["issues_credentials"]
    assert set(issued) == expected
    assert all(c["user_entered"] for c in issued.values())
    issued_to_client = SPEC["device"]["setup"]["credentials"]["issued_to_client"]
    assert all(any(name in entry for entry in issued_to_client) for name in expected)
    assert "credential:mesh_name" in DETAILS["login"]["inputs"]
    assert "credential:mesh_password" in DETAILS["login"]["inputs"]

    address = DETAILS["packet_crypto"]["address_bytes"]
    assert address["source"] == "credential:ble_address"
    credential_store = {"ble_address": VECTORS["connected_mac"]}
    connected_mac = credential_store[address["source"].removeprefix("credential:")]
    assert address_bytes(connected_mac).hex() == "2a53005e0000"
    wire = bytes.fromhex(VECTORS["notification_dc"]["wire_hex"])
    assert accept_notification(session_key(), connected_mac, wire) is not None
    wrong_node = connected_mac[:-1] + "b"
    assert accept_notification(session_key(), wrong_node, wire) is None


def test_addressing_values():
    text = DETAILS["addressing"]
    assert "0xffff" in text["broadcast"]
    assert "0x0000" in text["connected_node"]
    assert "0x8000" in text["group"]


def test_example_values_identify_no_real_unit():
    """Vectors use the RFC 7042 documentation range, not a real OUI."""
    assert VECTORS["connected_mac"].startswith("00:00:5e:00:53:")


def test_wifi_path_is_named_out_of_scope():
    assert "DNS override" in DETAILS["scope"]
    assert "out of scope" in DETAILS["scope"]


# --- advertisement --------------------------------------------------------


def _build_advertisement(device_type, wifi_mac=None, shifted=False):
    """Written from the docs page, not from the YAML."""
    payload = bytes.fromhex("112200000000") if shifted else b""
    payload += bytes.fromhex("1102") + bytes.fromhex("aabbccdd") + bytes([device_type])
    if wifi_mac is None:
        return payload + bytes(2)
    return payload + bytes(4) + bytes.fromhex(wifi_mac.replace(":", ""))


def _read_advertisement(payload):
    """Read a payload by the spec's own data."""
    layout = DETAILS["advertisement"]
    start = bytes.fromhex(layout["record_start_hex"])
    for row in layout["record_positions"]:
        at = row["record_at"]
        if len(payload) >= row["payload_length_at_least"] and payload[at : at + 2] == start:
            fields = {f["name"]: f for f in layout["record_fields"]}
            kind = payload[at + fields["device_type"]["offset"]]
            mac = fields["wifi_mac"]
            raw = payload[at + mac["offset"] : at + mac["offset"] + mac["length"]]
            return kind, ":".join(f"{b:02X}" for b in raw) if len(raw) == 6 else None
    return None


@pytest.mark.parametrize("shifted", [False, True])
@pytest.mark.parametrize("wifi_mac", [None, "00:00:5E:00:53:01"])
def test_advertisement_gives_the_device_type(shifted, wifi_mac):
    payload = _build_advertisement(31, wifi_mac, shifted)
    assert _read_advertisement(payload) == (31, wifi_mac)


def test_advertisement_without_information_is_ignored():
    blank = bytes.fromhex("112200000000")
    form = DETAILS["advertisement"]["no_information_form"]
    assert len(blank) == form["payload_length"]
    assert blank.hex().startswith(form["starts_hex"])
    assert _read_advertisement(blank) is None
    # Too short to carry a type.
    assert _read_advertisement(bytes.fromhex("1102aabbccdd")) is None


def test_no_scan_matcher_claims_other_telink_lights():
    assert set(SPEC["device"]["discovery"]) >= {"none"}
    assert "methods" not in SPEC["device"]["discovery"]
    assert "company_id" not in SPEC["device"]["identification"]["manufacturer_data"]


def test_advertisement_examples():
    examples = DETAILS["advertisement"]["examples"]
    assert examples[0]["payload_hex"] == _build_advertisement(31).hex()
    assert examples[1]["payload_hex"] == _build_advertisement(68, "00:00:5E:00:53:01", True).hex()
    for row in examples:
        kind, mac = _read_advertisement(bytes.fromhex(row["payload_hex"]))
        assert kind == row["device_type"]
        assert mac == row.get("wifi_mac")
        known = DETAILS["device_types"]
        assert any(kind in v for v in known.values() if isinstance(v, list))
