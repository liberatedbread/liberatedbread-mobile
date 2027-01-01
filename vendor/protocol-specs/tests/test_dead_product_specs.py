# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for products whose maker, service or app is gone or going.

ActronConnect, Airzone, Autarco, Flame Boss, Google Clips, Gear VR controller, IKAWA
Home, iKamand, Jacquard jacket, Lockitron Bolt, Martian Notifier, Plum Lightpad, Samsung
SmartCam, Sevenhugs Smart Remote, Tank Utility and Tile. Every algorithm is written out here from the spec's own description, and every
key and reading is invented.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import re
import struct
from pathlib import Path

import pytest
from catalogue import load_spec
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.cmac import CMAC

WIDTH = {"uint8": "B", "uint16": "H", "uint32": "I", "int8": "b", "int16": "h", "int32": "i"}


def varint(number: int) -> bytes:
    out = b""
    while True:
        number, low = number >> 7, number & 0x7F
        out += bytes([low | (0x80 if number else 0)])
        if not number:
            return out


def commands(spec: dict, uuid: str) -> dict:
    return next(
        c["commands"] for s in spec["services"] for c in s["characteristics"] if c["uuid"] == uuid
    )


def render(command: dict, **values) -> bytes:
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for item in command["template"]:
        if isinstance(item, int):
            out += bytes([item])
            continue
        name = item.strip("{}")
        param = command["parameters"][name]
        if param["type"] == "varint":
            out += varint(values[name])
        elif param["type"] == "bytes":
            assert param["min_length"] <= len(values[name]) <= param["max_length"]
            out += values[name]
        else:
            order = ">" if param.get("endianness") == "big" else "<"
            out += struct.pack(order + WIDTH[param["type"]], values[name])
    return out


def read(fields: list[dict], data: bytes) -> dict:
    out = {}
    for f in fields:
        raw = data[f["offset"] : f["offset"] + f["length"]]
        if f["type"] == "bool":
            out[f["name"]] = bool(raw[0] & f.get("mask", 0xFF))
        elif f["type"] in WIDTH:
            order = ">" if f.get("endianness") == "big" else "<"
            out[f["name"]] = struct.unpack(order + WIDTH[f["type"]], raw)[0]
        else:
            out[f["name"]] = raw
    return out


def reflected_crc16(data: bytes, polynomial: int, start: int) -> int:
    crc = start
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ polynomial if crc & 1 else crc >> 1
    return crc


# --- Google Clips -----------------------------------------------------------


def eax(key: bytes, nonce: bytes, plaintext: bytes, header: bytes = b"", tag: int = 16) -> bytes:
    def omac(kind: int, message: bytes) -> bytes:
        mac = CMAC(algorithms.AES(key))
        mac.update(bytes(15) + bytes([kind]) + message)
        return mac.finalize()

    counter = omac(0, nonce)
    stream = Cipher(algorithms.AES(key), modes.CTR(counter)).encryptor()
    ciphertext = stream.update(plaintext) + stream.finalize()
    full = bytes(
        a ^ b ^ c for a, b, c in zip(counter, omac(1, header), omac(2, ciphertext), strict=True)
    )
    return ciphertext + full[:tag]


def test_eax_matches_the_published_vector():
    # Bellare, Rogaway, Wagner: "The EAX Mode of Operation", second test vector.
    out = eax(
        bytes.fromhex("91945D3F4DCBEE0BF45EF52255F095A4"),
        bytes.fromhex("BECAF043B0A23D843194BA972C66DEBD"),
        bytes.fromhex("F7FB"),
        bytes.fromhex("FA3BFD4806EB53FA"),
    )
    assert out.hex().upper() == "19DD5C4C9331049D0BDAB0277408F67967E5"


def test_google_clips_session():
    spec = load_spec("google-clips")
    v = spec["protocol_details"]["test_vectors"]
    want = {k: bytes.fromhex(x) for k, x in v.items() if k != "origin"}

    host = ec.derive_private_key(int(v["host_private"], 16), ec.SECP256R1())
    camera = ec.derive_private_key(int(v["camera_private"], 16), ec.SECP256R1())
    numbers = camera.public_key().public_numbers()
    x_y = numbers.x.to_bytes(32, "big") + numbers.y.to_bytes(32, "big")
    assert x_y == want["camera_public"]

    # The key needs both coordinates of the shared point, and ECDH returns only x.
    # y follows from the curve; its sign follows from a point addition on the curve.
    shared = shared_point(int(v["host_private"], 16), (numbers.x, numbers.y))
    assert shared[0].to_bytes(32, "big") == host.exchange(ec.ECDH(), camera.public_key())
    pairing_key = hashlib.sha256(b"".join(n.to_bytes(32, "little") for n in shared)).digest()
    assert pairing_key == want["pairing_key"]

    def mac(key: bytes, message: bytes) -> bytes:
        return hmac.new(key, message, hashlib.sha256).digest()

    info = want["app_nonce"] + want["camera_nonce"]
    assert mac(pairing_key, b"\x01" + info) == want["app_proof"]
    assert mac(pairing_key, b"\x02" + info) == want["camera_proof"]
    prk = mac(b"links-session-key-hkdf-sha256", pairing_key)
    t1 = mac(prk, info + b"\x01")
    keys = t1 + mac(prk, t1 + info + b"\x02")[:16]
    assert keys == want["keys"]

    requests = commands(spec, "00010001-0003-1000-8000-001a11000100")
    plain = render(requests["keep_alive"], seq=5)
    assert plain == want["keep_alive_seq_5"]
    sealed = eax(keys[16:32], keys[32:48] + (1).to_bytes(3, "little"), plain, tag=12)
    assert varint(len(sealed)) + sealed == want["keep_alive_seq_5_on_air_first_message"]


def shared_point(scalar: int, point: tuple[int, int]) -> tuple[int, int]:
    p = 2**256 - 2**224 + 2**192 + 2**96 - 1

    def add(a, b):
        if a is None or b is None:
            return a or b
        if a[0] == b[0] and (a[1] + b[1]) % p == 0:
            return None
        if a == b:
            slope = (3 * a[0] * a[0] - 3) * pow(2 * a[1], -1, p) % p
        else:
            slope = (b[1] - a[1]) * pow(b[0] - a[0], -1, p) % p
        x = (slope * slope - a[0] - b[0]) % p
        return x, (slope * (a[0] - x) - a[1]) % p

    total = None
    while scalar:
        if scalar & 1:
            total = add(total, point)
        point = add(point, point)
        scalar >>= 1
    return total


@pytest.mark.parametrize(
    ("name", "field", "body"),
    [
        ("keep_alive", 3, b""),
        ("disable_connection_timeouts", 2048, b""),
        ("clear_update_required", 8, b"\x08\x00"),
        ("flash_leds", 35, b""),
        ("shutter_press", 42, b"\x08\x01"),
        ("shutter_release", 42, b"\x08\x02"),
        ("complete_session", 21, b""),
        ("open_wifi", 9, b"\x08\x00\x10\x01"),
        ("close_wifi", 10, b""),
    ],
)
def test_google_clips_requests_are_protobuf(name, field, body):
    command = commands(load_spec("google-clips"), "00010001-0003-1000-8000-001a11000100")[name]
    want = varint(field << 3 | 2) + varint(len(body)) + body + varint(38 << 3) + varint(300)
    assert render(command, seq=300) == want
    assert command.get("command_id", field) == field


# --- Samsung Gear VR controller ---------------------------------------------


def test_gear_vr_controller_packet():
    spec = load_spec("samsung-gear-vr-controller")
    vectors = spec["protocol_details"]["test_vectors"]
    packet, want = bytes.fromhex(vectors["packet"]), vectors["decoded"]
    assert len(packet) == 60
    fields = next(
        c["format"]
        for s in spec["services"]
        for c in s["characteristics"]
        if c["uuid"] == "c8c51726-81bc-483b-a052-f7a14ea3d281"
    )
    got = read(fields, packet)

    motion = spec["protocol_details"]["motion"]
    g, dps = motion["accelerometer_lsb_per_g"], motion["gyroscope_lsb_per_degree_per_second"]
    assert got["timestamp_us"] == want["timestamp_us"]
    assert [got[f"accel_{a}_raw"] / g for a in "xyz"] == want["accel_g"]
    assert round(got["gyro_x_raw"] / dps, 2) == want["gyro_x_dps"]
    assert round(got["gyro_z_raw"] / dps, 2) == want["gyro_z_dps"]
    assert got["temperature_c"] == want["temperature_c"]
    assert got["battery_percent"] == want["battery_percent"]
    buttons = [f["name"] for f in fields if f["type"] == "bool" and got[f["name"]]]
    assert buttons == want["buttons"]

    b0, b1, b2 = got["touchpad"]
    assert ((b0 >> 4) & 3 == 1) is want["touching"]
    assert ((b0 & 0x0F) << 6 | b1 >> 2) == want["touchpad_x"]
    assert ((b1 & 0x03) << 8 | b2) == want["touchpad_y"]

    # Samples 2 and 3 repeat the first layout, about 4.85 ms apart.
    times = [struct.unpack("<I", packet[n : n + 4])[0] for n in (0, 16, 32)]
    assert [b - a for a, b in zip(times, times[1:], strict=False)] == [4850, 4850]


def test_gear_vr_controller_start_order():
    steps = load_spec("samsung-gear-vr-controller")["initialization"]
    assert steps[0]["subscribe"] is True
    assert [s["write"] for s in steps[1:]] == [[0x08, 0x00], [0x01, 0x00]]
    assert steps[1]["expect_response"] is True
    every = commands(
        load_spec("samsung-gear-vr-controller"), "c8c51726-81bc-483b-a052-f7a14ea3d282"
    )
    assert [0x02, 0x00] not in [c["value"] for c in every.values()]


# --- IKAWA Home -------------------------------------------------------------


def ikawa_frame(message: bytes) -> bytes:
    body = message + reflected_crc16(message, 0x8408, 0xFFFF).to_bytes(2, "big")
    escaped = body.replace(b"\x7d", b"\x7d\x5d").replace(b"\x7e", b"\x7d\x5e")
    return b"\x7e" + escaped + b"\x7e"


def test_ikawa_frames():
    assert reflected_crc16(b"123456789", 0x8408, 0xFFFF) == 0x6F91
    spec = load_spec("ikawa-home-roaster")
    vectors = spec["protocol_details"]["test_vectors"]
    requests = commands(spec, "851a4582-19c1-4e6c-ab37-e7a03766ba16")
    assert ikawa_frame(render(requests["read_status"], seq=1)).hex() == vectors["read_status_seq_1"]
    assert (
        ikawa_frame(render(requests["read_status"], seq=126)).hex()
        == vectors["read_status_seq_126"]
    )
    assert (
        ikawa_frame(render(requests["read_profile"], seq=2)).hex() == vectors["read_profile_seq_2"]
    )


def fields_of(message: bytes) -> list[tuple[int, int | bytes]]:
    """Read a protobuf message that holds only varints and length-delimited fields."""
    out, at = [], 0

    def number() -> int:
        nonlocal at
        value = shift = 0
        while True:
            byte = message[at]
            at += 1
            value |= (byte & 0x7F) << shift
            shift += 7
            if not byte & 0x80:
                return value

    while at < len(message):
        key = number()
        if key & 7 == 0:
            out.append((key >> 3, number()))
        else:
            assert key & 7 == 2
            size = number()
            out.append((key >> 3, message[at : at + size]))
            at += size
    return out


def test_ikawa_profile_request_nests_correctly():
    def pair(field: int, time_s: float, value: int) -> bytes:
        body = b"\x08" + varint(round(time_s * 10)) + b"\x10" + varint(value)
        return bytes([field << 3 | 2]) + varint(len(body)) + body

    profile = b"\x08\x01" + pair(4, 0, 1500) + pair(4, 300, 2200) + pair(5, 0, 200) + b"\x30\x01"
    profile += pair(7, 400, 210)
    inner = b"\x0a" + varint(len(profile)) + profile
    command = commands(
        load_spec("ikawa-home-roaster"), "851a4582-19c1-4e6c-ab37-e7a03766ba16"
    )["write_profile"]
    message = render(
        command, seq=7, message_length=len(inner), profile_length=len(profile), profile=profile
    )
    top = dict(fields_of(message))
    assert (top[1], top[2]) == (16, 7)
    assert fields_of(top[4]) == [(1, profile)]
    points = [fields_of(v) for n, v in fields_of(profile) if n == 4]
    assert points == [[(1, 0), (2, 1500)], [(1, 3000), (2, 2200)]]
    assert command["advanced"] is True


# --- iKamand ----------------------------------------------------------------


def test_ikamand_bodies_are_form_text():
    spec = load_spec("kamado-joe-ikamand")
    start = spec["commands"]["start_cook"]["body"]
    body = start.format(target_c=110, end_time=1798531200, now=1798444800)
    example = next(e for e in spec["http_endpoints"] if e["path"] == "/cgi-bin/cook")
    assert body == example["request_body"]["example"]
    names = {f["name"] for f in example["request_body"]["fields"]}
    for command in spec["commands"].values():
        for item in filter(None, command.get("body", "").split("&")):
            assert item.split("=")[0] in names


def test_ikamand_setup_form_example():
    steps = load_spec("kamado-joe-ikamand")["device"]["setup"]["methods"][0]["steps"]
    note = next(s["notes"] for s in steps if "Base64" in s["action"])
    name, encoded = re.search(r"the name (\w+) is written (\S+)\.$", note).groups()
    assert base64.b64encode(name.encode()).decode() == encoded


# --- Lockitron Bolt ---------------------------------------------------------


def test_lockitron_bolt_messages():
    assert reflected_crc16(b"123456789", 0xA001, 0) == 0xBB3D
    spec = load_spec("lockitron-bolt")
    base = spec["protocol_details"]["test_vectors"]
    request_id = bytes.fromhex(base["request_id"])
    lock = commands(spec, "562e4701-c08e-4547-a7b0-908823260df3")

    def checksum(data: bytes) -> bytes:
        return reflected_crc16(data, 0xA001, 0).to_bytes(2, "big")

    for v in (base, base["long_mixed_case_key"]):
        key = v["access_key"].encode("ascii")
        number = bytes.fromhex(base["connection_number"])
        proof = hmac.new(key.lower(), number, hashlib.sha1).digest()
        first = b"\x50" + request_id + bytes([len(proof)]) + proof
        assert (first + checksum(first)).hex() == v["first_message"]

        for name, state in (("unlock", 0), ("lock", 1)):
            inner = bytearray(bytes.fromhex(base["random_bytes"]))
            inner[5] = state
            plain = bytes(inner) + checksum(bytes(inner))
            aes = algorithms.AES(key[:16].ljust(16, b"\0"))
            cipher = Cipher(aes, modes.CBC(bytes(16))).encryptor()
            encrypted = cipher.update(plain) + cipher.finalize()
            head = b"\x1c" + request_id + b"\x10" + encrypted
            message = render(
                lock[name], request_id=request_id, encrypted=encrypted, checksum=checksum(head)
            )
            assert message.hex() == v[name]
    assert lock["unlock"]["advanced"] is True

    head = b"\x60" + request_id + b"\x00"
    refresh = render(lock["refresh"], request_id=request_id, checksum=checksum(head))
    assert refresh.hex() == "60c0de009c47"


# --- Martian Notifier -------------------------------------------------------


def test_martian_notifier_frames():
    spec = load_spec("martian-notifier")
    framing = spec["bluetooth_classic"]["serial"]["framing"]
    sent = {
        "read_battery": {},
        "read_build": {},
        "keep_alive": {},
        "set_time": {"unix_time": 1798444800},
        "set_date": {"month": 12, "day": 28},
    }
    assert set(sent) == set(spec["commands"])
    for name, values in sent.items():
        frame = render(spec["commands"][name], **values)
        assert (frame[0], frame[-1]) == (0x3C, 0x3E)
        assert frame[framing["length_offset"]] + framing["length_adjust"] == len(frame)
    assert render(spec["commands"]["set_time"], unix_time=1798444800)[4:8].hex() == "6b321700"


def test_martian_notifier_battery_answer():
    response = load_spec("martian-notifier")["commands"]["read_battery"]["response"]
    answer = bytes.fromhex(response["notes"].split(":")[1].split(" is ")[0].replace(" ", ""))
    assert len(answer) == response["length"]
    assert answer.startswith(bytes.fromhex(response["prefix"].replace(" ", "")))
    assert read(response["format"], answer) == {
        "firmware_major": 5,
        "firmware_minor": 16,
        "battery_percent": 80,
    }


# --- Samsung SmartCam -------------------------------------------------------


def test_smartcam_bodies_are_json():
    spec = load_spec("samsung-smartcam-snh")
    values = {"pan": -1, "tilt": 0, "preset": 2, "mode": "Auto", "level": 5, "state": "On"}
    for command in spec["commands"].values():
        body = command["body"]
        for name in command.get("parameters", {}):
            body = body.replace("{" + name + "}", str(values[name]))
        parsed = json.loads(body)
        # Every menu needs the channel except recording, system, network and io's status light.
        assert parsed.get("Channel") == 0 or list(parsed) == ["StatusLED.State"]
        assert command["path"].startswith("/stw-cgi-rest/")
    stop = json.loads(spec["commands"]["pan_tilt_stop"]["body"])
    assert (stop["Pan"], stop["Tilt"]) == (0, 0)


# --- Tile -------------------------------------------------------------------


def test_tile_channel():
    spec = load_spec("tile-trackers")
    v = spec["protocol_details"]["test_vectors"]
    send = commands(spec, "9d410018-35d6-f4dd-ba60-e7bd8dc491c0")
    key, token, rand_a = (
        base64.b64decode(v["auth_key"]),
        bytes.fromhex(v["token"]),
        bytes.fromhex(v["rand_a"]),
    )

    def mac(secret: bytes, data: bytes) -> bytes:
        return hmac.new(secret, data, hashlib.sha256).digest()

    assert render(send["authenticate"], token=token, rand_a=rand_a).hex() == v["authenticate"]
    answer = bytes.fromhex(v["authenticate_answer"])
    assert answer[:6] == b"\x00" + token + b"\x15"
    assert answer[16:] == mac(key, rand_a.ljust(16, b"\0") + answer[6:16].ljust(16, b"\0"))[4:8]

    assert render(send["open_channel"], token=token, rand_a=rand_a).hex() == v["open_channel"]
    opened = bytes.fromhex(v["open_channel_answer"])
    assert opened[:6] == b"\x00" + token + b"\x12"
    channel, theirs = opened[6], opened[7:20]
    secret = mac(key, rand_a + theirs + bytes([channel]) + token)[:16]
    assert secret.hex() == v["session_key"]

    def signature(counter: int, message: bytes) -> bytes:
        data = counter.to_bytes(8, "little") + bytes([1, len(message)]) + message
        return mac(secret, data[:32].ljust(32, b"\0"))[:4]

    ready = render(send["ready"], channel=channel, signature=signature(1, b"\x12\x13"))
    assert ready.hex() == v["ready"]
    ring = render(
        send["ring"], channel=channel, volume=3, signature=signature(2, b"\x05\x02\x01\x03")
    )
    assert ring.hex() == v["ring_high"]


# --- Jacquard jacket --------------------------------------------------------


def test_jacquard_threads():
    details = load_spec("levis-jacquard-jacket")["protocol_details"]
    steps, v = details["threads"]["steps"], details["test_vectors"]
    assert len(steps) == 16

    first, second = bytes.fromhex(v["first_packet"]), bytes.fromhex(v["second_packet"])
    assert (len(first), len(second)) == (18, 18)
    assert [int.from_bytes(p[:2], "little") for p in (first, second)] == [0, 2]
    frames = [first[2:]]
    for packed in (second[2:10], second[10:18]):
        halves = [h for byte in packed for h in (byte >> 4, byte & 0x0F)]
        frames.append(bytes((a + steps[h]) % 256 for a, h in zip(frames[-1], halves, strict=True)))
    assert [f.hex() for f in frames] == v["frames"]


# --- Sevenhugs Smart Remote -------------------------------------------------


def test_sevenhugs_session():
    v = load_spec("sevenhugs-smart-remote")["protocol_details"]["test_vectors"]

    def hkdf_sha512(info: bytes) -> bytes:
        secret = bytes.fromhex(v["shared_secret"])
        prk = hmac.new(b"Control-Salt", secret, hashlib.sha512).digest()
        return hmac.new(prk, info + b"\x01", hashlib.sha512).digest()[:32]

    write_key = hkdf_sha512(b"Control-Write-Encryption-Key")
    assert write_key.hex() == v["write_key"]
    assert hkdf_sha512(b"Control-Read-Encryption-Key").hex() == v["read_key"]
    sealed = ChaCha20Poly1305(write_key).encrypt(bytes(4) + b"HuMiThFr", v["body"].encode(), None)
    assert sealed.hex() == v["encrypted_body"]


# --- Plum Lightpad ----------------------------------------------------------


def test_plum_lightpad_requests():
    spec = load_spec("plum-lightpad")
    pad = "8429176c-bf88-4aee-be07-b6a9064cf1ab"
    values = {"lpid": pad, "llid": pad, "level": 128, "enabled": "false"}  # JSON spelling
    bodies = {}
    for name, command in spec["commands"].items():
        body = command["body"]
        for key in command["parameters"]:
            body = body.replace("{" + key + "}", str(values.get(key, "")))
        bodies[name] = json.loads(body)
    assert bodies["set_level"] == {"lpid": pad, "level": 128}
    assert bodies["set_ring_on_motion"] == {"lpid": pad, "config": {"glowEnabled": False}}

    udp = next(
        m["udp_broadcast"]
        for m in spec["device"]["discovery"]["methods"]
        if m["type"] == "udp_broadcast"
    )
    assert bytes.fromhex(udp["probe_hex"]) == b"PLUM"
    answer = f"PLUM 8888 {pad} 8443".split(udp["delimiter"])
    assert answer[int(udp["response_match"][0]["source"].removeprefix("field:"))] == "PLUM"
    key = udp["identity_mapping"]["stable_keys"][0]
    assert answer[int(key["source"].removeprefix("field:"))] == pad


def test_plum_lightpad_bluetooth_examples_are_json():
    spec = load_spec("plum-lightpad")
    for command in commands(spec, "dead0002-beef-caff-babe-000000000000").values():
        message = json.loads(re.search(r"\{.*\}", command["description"]).group(0))
        assert message["method"] == "POST"
        assert set(command.get("parameters", {})) == set(message) - {"method", "request"}


# --- Airzone ----------------------------------------------------------------


def test_airzone_bodies_name_a_zone():
    spec = load_spec("airzone-local-api")
    values = {"system": 1, "zone": 2, "temperature": 21.5, "mode": 3}
    changed = {}
    for name, command in spec["commands"].items():
        body = command["body"]
        for key in command.get("parameters", {}):
            body = body.replace("{" + key + "}", str(values[key]))
        parsed = json.loads(body)
        assert (command["method"] == "PUT") is (len(parsed) == 3)
        changed[name] = {k: v for k, v in parsed.items() if k not in ("systemID", "zoneID")}
    assert changed == {
        "read_zones": {},
        "zone_on": {"on": 1},
        "zone_off": {"on": 0},
        "set_temperature": {"setpoint": 21.5},
        "set_mode": {"mode": 3},
    }
    mode = spec["commands"]["set_mode"]["parameters"]["mode"]
    assert dict(zip(mode["allowed"], mode["labels"], strict=True))[6] == "auxiliary heating"


# --- Autarco ----------------------------------------------------------------


def registers(reply: str) -> list[int]:
    frame = bytes.fromhex(reply)
    transaction, protocol, length = struct.unpack(">HHH", frame[:6])
    assert (protocol, length) == (0, len(frame) - 6)
    assert frame[6:9] == bytes([1, 4, len(frame) - 9])
    return list(struct.unpack(f">{frame[8] // 2}H", frame[9:]))


def test_autarco_requests():
    spec = load_spec("autarco-inverter-modbus")
    starts = {}
    for name, command in spec["commands"].items():
        example = bytes.fromhex(command["example_body"])
        body = command["body"].replace("{transaction_id}", example[:2].hex())
        body = body.replace("{length}", "0006").replace("{unit_id}", "01")
        body = body.replace("{limit}", (5000).to_bytes(2, "big").hex())
        assert bytes.fromhex(body) == example
        function, address, value = struct.unpack(">BHH", example[7:])
        starts[name] = (function, address, value)
    assert [starts[f"read_block_{n}"] for n in (1, 2, 3, 4)] == [
        (4, start, 20) for start in (2999, 3019, 3039, 3059)
    ]
    assert starts["turn_off"] == (6, 3006, 0xDE)
    assert starts["turn_on"] == (6, 3006, 0xBE)
    assert starts["enable_power_limit"] == (6, 3069, 0xAA)
    assert starts["set_power_limit"] == (6, 3051, 5000)


def test_autarco_replies():
    formats = load_spec("autarco-inverter-modbus")["payload_formats"]
    got = {}
    for name in ("Block1Reply", "Block2Reply"):
        words = registers(formats[name]["example"])
        assert len(words) == 20
        for field in formats[name]["fields"]:
            value = words[field["offset"]]
            if field["type"] == "uint32":
                value = value << 16 | words[field["offset"] + 1]
            got[field["name"]] = round(value * field.get("scale", 1), 1)
    assert (got["product_model"], got["ac_power"], got["dc_power"]) == (0x0503, 3120, 3215)
    assert (got["energy_total"], got["energy_today"]) == (41873, 18.7)
    assert (got["pv1_voltage"], got["pv1_current"]) == (612.3, 2.4)
    assert [got[f"ac_voltage_l{n}"] for n in (1, 2, 3)] == [234.1, 235.2, 233.8]
    # Power has to roughly match voltage times current on the three phases.
    total = sum(got[f"ac_voltage_l{n}"] * got[f"ac_current_l{n}"] for n in (1, 2, 3))
    assert abs(total - got["ac_power"]) < 0.05 * got["ac_power"]


# --- Flame Boss -------------------------------------------------------------


def test_flame_boss_bodies_are_json():
    spec = load_spec("flame-boss-controllers")
    values = {
        "device_id": "123456",
        "tenths_c": 1070,
        "enabled": "true",
        "probe": 2,
        "action": '"keep_warm"',
        "done_tenths_c": 930,
        "warm_tenths_c": 660,
        "slot": 0,
        "ssid": "Example Home",
        "password": "example password",
    }
    sent = {}
    for name, command in spec["commands"].items():
        if command["transport"] != "mqtt":
            assert (command["method"], command["path"]) == ("GET", "/switch")
            continue
        body = command["body"]
        for key in command["parameters"]:
            body = body.replace("{" + key + "}", str(values[key]))
        assert command["path"].replace("{device_id}", "123456") == "flameboss/123456/recv"
        sent[name] = json.loads(body)
    assert sent["sync"] == {"name": "sync"}
    assert sent["set_target"] == {"name": "set_temp", "value": 1070}
    assert sent["set_pit_alarm"] == {"name": "pit_alarm", "enabled": True, "range": 1070}
    assert sent["set_meat_alarm"]["action"] == "keep_warm"
    assert sent["silence"] == {"name": "alarm_ack"}
    # Every choice for the meat alarm has to leave valid JSON behind.
    alarm = spec["commands"]["set_meat_alarm"]["parameters"]["action"]
    assert [json.loads(choice) for choice in alarm["allowed"]] == [False, True, "keep_warm"]


def test_flame_boss_page_example_reads_as_described():
    page = (Path(__file__).parents[1] / "docs/devices/flame-boss-controllers.md").read_text(
        encoding="utf-8"
    )
    reading = json.loads(re.search(r'^\{"name":"temps","cook_id".*$', page, re.M)[0])
    celsius = [None if t == -32767 else t / 10 for t in reading["temps"]]
    assert celsius == [107.2, 65.5, None, None]
    assert reading["blower"] / 100 == 25
    # 1070 tenths of a degree Celsius is the 225 °F that the page and the spec promise.
    assert round(reading["set_temp"] / 10 * 9 / 5 + 32) == 225


def test_flame_boss_older_firmware_writes_hexadecimal():
    notes = load_spec("flame-boss-controllers")["protocol_details"]["older_firmware"]["notes"]
    digits = re.search(r"\b[0-9a-f]{20,}\b", notes)[0]
    assert json.loads(bytes.fromhex(digits)) == {"name": "sync"}


# --- Tank Utility -----------------------------------------------------------


def test_tank_utility_exchange():
    server = load_spec("tank-utility-monitor")["protocol_details"]["replacement_server"]
    clock, readings = server["exchange"]
    asked = json.loads(clock["request_example"])
    assert re.fullmatch(r"[0-9a-f]{24}", asked["deviceId"])
    assert json.loads(clock["reply"]) == {"error": "", "statusCode": 200}

    known = {field["name"] for field in server["reading_fields"]}
    rows = json.loads(readings["request_example"])
    assert rows and all(set(row) <= known and 0 <= row["tank"] <= 100 for row in rows)

    answer = json.loads(readings["reply"])
    # Nothing in the answer may offer new firmware or change a setting.
    assert answer["updateAvailable"] is False and answer["fotaAvailable"] is False
    rest = {k: v for k, v in answer.items() if k not in ("updateAvailable", "fotaAvailable")}
    assert rest.pop("statusCode") == 200 and rest.pop("error") == "" and rest.pop("bandwidth") == 0
    assert set(rest.values()) == {-1}


def test_tank_utility_setup_body_fits():
    spec = load_spec("tank-utility-monitor")
    steps = spec["device"]["setup"]["methods"][0]["steps"]
    action = next(step["action"] for step in steps if step["action"].startswith("POST"))
    template = action[action.index("{") :]
    body = template.replace("<name>", "n" * 32).replace("<password>", "p" * 32)
    body = body.replace("<your DNS server>", "192.0.2.53")
    assert set(json.loads(body)) == {
        "bssid", "ssid", "pass", "ip", "mask", "gw", "dns1", "dns2", "phymode",
    }  # fmt: skip
    # The monitor takes at most 1000 bytes, headers included.
    assert len(body.encode()) + 256 <= 1000


# --- ActronConnect ----------------------------------------------------------


def test_actronconnect_only_reads():
    spec = load_spec("actronconnect-module")
    assert {command["method"] for command in spec["commands"].values()} == {"GET"}
    paths = {endpoint["path"] for endpoint in spec["http_endpoints"]}
    assert {command["path"] for command in spec["commands"].values()} == paths
    assert {entity["state_endpoint"] for entity in spec["entities"]} <= paths
    fields = {
        field["name"]
        for endpoint in spec["http_endpoints"]
        for field in endpoint["response_body"]["fields"]
    }
    for entity in spec["entities"]:
        assert re.search(r"Field (\w+)", entity["notes"])[1] in fields
