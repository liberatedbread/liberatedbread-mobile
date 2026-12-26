"""Independent xTool O1 WS-V2, discovery and consumable vectors."""

import json
from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.padding import PKCS7

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/xtool-o1-omni.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]


def crc16_arc(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xA001 if crc & 1 else 0)
    return crc & 0xFFFF


def encode_frame(payload):
    header = bytearray(10)
    header[:2] = b"\xba\xbe"
    header[2:5] = len(payload).to_bytes(3, "big")
    header[5] = 4
    header[6:8] = crc16_arc(payload).to_bytes(2, "big")
    header[8:10] = crc16_arc(header[:8]).to_bytes(2, "big")
    return bytes(header) + payload


def decode_frames(buffer):
    frames = []
    position = 0
    while position + 10 <= len(buffer):
        if buffer[position : position + 2] != b"\xba\xbe":
            position += 1
            continue
        header = buffer[position : position + 8]
        header_crc = int.from_bytes(buffer[position + 8 : position + 10], "big")
        if crc16_arc(header) != header_crc:
            position += 1
            continue
        length = int.from_bytes(buffer[position + 2 : position + 5], "big")
        total = 10 + length
        if position + total > len(buffer):
            break
        protocol = buffer[position + 5]
        payload = buffer[position + 10 : position + total]
        if not protocol & 0x80:
            payload_crc = int.from_bytes(buffer[position + 6 : position + 8], "big")
            if crc16_arc(payload) != payload_crc:
                position += 1
                continue
        frames.append((protocol & 0x7F, payload))
        position += total
    return frames, buffer[position:]


def stream_decode(chunks):
    buffer = b""
    frames = []
    for chunk in chunks:
        buffer += chunk
        decoded, buffer = decode_frames(buffer)
        frames.extend(decoded)
    return frames, buffer


def test_ws_v2_frame_vector_and_every_stream_split():
    vector = DETAILS["ws_v2_framing"]["synthetic_vector"]
    payload = vector["payload_json"].encode("utf-8")
    expected = bytes.fromhex(vector["frame_hex"])
    assert crc16_arc(payload) == int(vector["payload_crc16"], 0)
    assert crc16_arc(expected[:8]) == int(vector["header_crc16"], 0)
    assert encode_frame(payload) == expected

    for split in range(len(expected) + 1):
        frames, remainder = stream_decode((expected[:split], expected[split:]))
        assert frames == [(4, payload)]
        assert remainder == b""

    frames, remainder = stream_decode((b"noise", expected + expected))
    assert frames == [(4, payload), (4, payload)]
    assert remainder == b""


def test_ws_v2_rejects_a_bad_payload_crc_without_emitting_json():
    vector = DETAILS["ws_v2_framing"]["synthetic_vector"]
    tampered = bytearray.fromhex(vector["frame_hex"])
    tampered[-1] ^= 1
    frames, _ = stream_decode((bytes(tampered),))
    assert frames == []


def test_corrupted_length_header_resynchronizes_to_the_next_valid_frame():
    damaged = bytearray(encode_frame(b"{}"))
    damaged[2] = 1
    frames, remainder = stream_decode((bytes(damaged) + encode_frame(b"{}"),))
    assert frames == [(4, b"{}")]
    assert remainder == b""


def test_discovery_aes_cbc_vector_and_asymmetric_key_roles():
    discovery = DETAILS["discovery"]
    vector = discovery["synthetic_vector"]
    plaintext = vector["plaintext_json"].encode("utf-8")
    primary = discovery["primary_key_ascii"].encode("ascii")
    common = discovery["common_key_ascii"].encode("ascii")
    assert len(primary) == len(common) == 32
    assert primary != common
    assert json.loads(plaintext)["data"]["key"].encode("ascii") == common

    padder = PKCS7(128).padder()
    padded = padder.update(plaintext) + padder.finalize()
    encryptor = Cipher(algorithms.AES(primary), modes.CBC(bytes.fromhex(vector["iv_hex"]))).encryptor()
    ciphertext = encryptor.update(padded) + encryptor.finalize()
    assert ciphertext == bytes.fromhex(vector["ciphertext_hex"])

    decryptor = Cipher(algorithms.AES(primary), modes.CBC(bytes.fromhex(vector["iv_hex"]))).decryptor()
    padded = decryptor.update(ciphertext) + decryptor.finalize()
    unpadder = PKCS7(128).unpadder()
    assert unpadder.update(padded) + unpadder.finalize() == plaintext


def cartridge_color(serial):
    types = {"U": "UV", "D": "DTG"}
    colors = {
        "C": "Cyan",
        "M": "Magenta",
        "Y": "Yellow",
        "K": "Black",
        "W": "White",
        "S": "White",
        "V": "Varnish",
        "F": "Moisturizing fluid",
    }
    code = serial[6:8]
    return f"{types[code[:1]]} {colors[code[1:2]]}"


def cartridge_percent(remain_ml, full_ml):
    if full_ml <= 0 or remain_ml < 0:
        return None
    return round(max(0.0, min(100.0, remain_ml / full_ml * 100.0)), 1)


def test_consumable_color_and_volume_vectors():
    for vector in DETAILS["consumables"]["synthetic_vectors"]:
        if vector.get("exist") is False:
            assert cartridge_percent(vector["remain_ml"], vector["full_ml"]) is None
            assert vector["percent"] is None
            continue
        assert cartridge_color(vector["serial"]) == vector["color"]
        assert cartridge_percent(vector["remain_ml"], vector["full_ml"]) == vector["percent"]


def test_only_upstream_reported_writes_are_exposed():
    expected_writes = {
        "fill_light_on": ("POST", "/v1/project/device/fill-light", {"action": "on"}),
        "fill_light_off": ("POST", "/v1/project/device/fill-light", {"action": "off"}),
        "air_purifier_on": ("PUT", "/v1/platform/device/config", {"airPurifierSpeed": 500}),
        "air_purifier_off": ("PUT", "/v1/platform/device/config", {"airPurifierSpeed": 0}),
    }
    writes = {}
    for name, command in SPEC["commands"].items():
        body = json.loads(command["example_body"])
        method = {"get": "GET", "post": "POST", "put": "PUT"}[command["channel"]]
        assert body["method"] == method
        assert body["url"] == command["action"]
        assert body["data"] == command["arguments"]
        assert body["sessionToken"] == "synthetic-session"
        assert "transport" not in command
        assert command["verification"] == "reported"
        if command["channel"] != "get":
            writes[name] = (method, body["url"], body["data"])
    assert writes == expected_writes

    serialized = json.dumps(SPEC["commands"])
    for route in (
        "/v1/device/ink_tank/set_volume",
        "/v1/device/ink_tank/set-info",
        "/v1/device/moisture_tank/debug_write",
        "/v1/project/print/start-offline",
        "/v1/project/device/control",
        "/v1/project/task/cancel",
    ):
        assert route not in serialized


def test_websocket_frame_contract_supports_every_command():
    channels = {channel["name"]: channel for channel in SPEC["websocket"]["channels"]}
    for command in SPEC["commands"].values():
        body = json.loads(command["example_body"])
        frame = channels[command["channel"]]["frame"]
        assert frame["type"] == "request"
        assert frame["method"] == body["method"]
        assert frame["url"] == "{action}"
        assert frame["data"] == "{arguments}"
        assert frame["timestamp"] == "{timestamp_ms}"
        assert frame["transactionId"] == "{request_id}"
        assert frame["sessionToken"] == "{xtool_session_token}"


def test_pairing_and_firmware_boundaries():
    websocket = SPEC["websocket"]
    assert websocket["connect"]["port"] == 28900
    assert websocket["connect"]["scheme"] == "wss"
    assert websocket["connect"]["tls"]["verification"] == "trust_on_first_use"
    assert websocket["pairing"]["credential_name"] == "xtool_pairing_token"
    parity = websocket["pairing"]["register_frame"]
    assert parity["url"] == "/v1/user/parity"
    assert parity["data"]["token"] == "{credential}"
    assert DETAILS["pairing"]["outcomes"][406].startswith("Unknown or missing token")
    assert SPEC["device"]["testing"]["status"] == "untested"

    image = SPEC["features"][0]["dfu"]["image"]
    assert "86c11b591ceb7ed0f0199080cf5f83de30977a23dedefb25df24a34878c73618" in image["notes"]
    assert SPEC["features"][0]["dfu"]["recovery"]["interrupted"] == "unknown"
