"""Independent eufyMake E1 signing, cloud-frame and telemetry vectors."""

import hashlib
import hmac
import struct
from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.padding import PKCS7

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/eufymake-e1.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
IV = DETAILS["cloud_mqtt"]["encryption"]["iv_ascii"].encode("ascii")


def test_key_exchange_hmac_vector():
    vector = DETAILS["session_key_exchange"]["synthetic_vector"]
    message = "+".join(
        (
            vector["request_ts"],
            vector["request_once"],
            vector["encrypted_client_public_key"],
        )
    )
    actual = hmac.new(
        vector["static_local_key"].encode("ascii"),
        message.encode("ascii"),
        hashlib.sha256,
    ).hexdigest()
    assert actual == vector["expected_hmac_sha256"]


def test_api_request_hmac_uses_ascii_share_key_and_omits_get_body():
    vector = DETAILS["api_request_signing"]["synthetic_vectors"]
    key = vector["share_key_hex"].encode("ascii")
    prefix = f"{vector['request_ts']}+{vector['request_once']}"
    post = hmac.new(
        key,
        f"{prefix}+{vector['body_cipher']}".encode("ascii"),
        hashlib.sha256,
    ).hexdigest()
    get = hmac.new(key, prefix.encode("ascii"), hashlib.sha256).hexdigest()
    assert post == vector["post_expected_hmac_sha256"]
    assert get == vector["get_expected_hmac_sha256"]
    assert post != get
    assert len(bytes.fromhex(vector["share_key_hex"])) == 16


def encrypt(key, plaintext):
    padder = PKCS7(128).padder()
    padded = padder.update(plaintext) + padder.finalize()
    encryptor = Cipher(algorithms.AES(key), modes.CBC(IV)).encryptor()
    return encryptor.update(padded) + encryptor.finalize()


def decrypt(key, ciphertext):
    decryptor = Cipher(algorithms.AES(key), modes.CBC(IV)).decryptor()
    padded = decryptor.update(ciphertext) + decryptor.finalize()
    unpadder = PKCS7(128).unpadder()
    return unpadder.update(padded) + unpadder.finalize()


def xor_checksum(data):
    result = 0
    for value in data:
        result ^= value
    return result


def build_app_frame(key, plaintext, guid):
    ciphertext = encrypt(key, plaintext)
    total = 64 + len(ciphertext) + 1
    if total <= 0xFFFF:
        magic = b"MA"
        size = struct.pack("<H", total)
    else:
        magic = b"MB"
        size = struct.pack("<I", total + 2)
    device_guid = guid.encode("ascii").ljust(37, b"\x00")[:37]
    header = (
        magic
        + size
        + bytes((0x05, 0x01, 0x02, 0x05, 0x46, 0xC0))
        + struct.pack("<H", 0)
        + struct.pack("<I", 0)
        + device_guid
        + b"\x00" * 11
    )
    assert len(header) == 64 + (2 if magic == b"MB" else 0)
    frame = header + ciphertext
    return frame + bytes((xor_checksum(frame),))


def parse_frame(wire):
    if wire[:2] == b"MA":
        size_bytes = 2
        declared = int.from_bytes(wire[2:4], "little")
        expected = len(wire)
    elif wire[:2] == b"MB":
        size_bytes = 4
        declared = int.from_bytes(wire[2:6], "little")
        expected = len(wire)
    else:
        raise ValueError("bad magic")
    assert declared == expected
    m5 = wire[2 + size_bytes + 2]
    header_size = (64 if m5 == 2 else 24) + size_bytes - 2
    ciphertext = wire[header_size:-1]
    assert len(ciphertext) > 0 and len(ciphertext) % 16 == 0
    return m5, header_size, ciphertext, xor_checksum(wire[:-1]) == wire[-1]


def test_cloud_mqtt_deterministic_ciphertext_and_single_frame_round_trip():
    vector = DETAILS["cloud_mqtt"]["synthetic_vector"]
    key = bytes.fromhex(vector["key_hex"])
    plaintext = vector["plaintext_json"].encode("utf-8")
    expected = bytes.fromhex(vector["expected_ciphertext_hex"])
    assert encrypt(key, plaintext) == expected
    assert decrypt(key, expected) == plaintext

    frame = build_app_frame(key, plaintext, vector["device_guid"])
    m5, header_size, ciphertext, checksum_ok = parse_frame(frame)
    assert m5 == 2
    assert header_size == 64
    assert ciphertext == expected
    assert checksum_ok
    assert decrypt(key, ciphertext) == plaintext

    tampered = bytearray(frame)
    tampered[-1] ^= 1
    assert not parse_frame(bytes(tampered))[3]


def test_cloud_mqtt_wide_mb_frame_and_size_accounting():
    vector = DETAILS["cloud_mqtt"]["synthetic_vector"]
    key = bytes.fromhex(vector["key_hex"])
    plaintext = b"\x00" * 65536
    frame = build_app_frame(key, plaintext, vector["device_guid"])
    assert frame[:2] == b"MB"
    assert int.from_bytes(frame[2:6], "little") == len(frame)
    m5, header_size, ciphertext, checksum_ok = parse_frame(frame)
    assert m5 == 2
    assert header_size == 66
    assert checksum_ok
    assert decrypt(key, ciphertext) == plaintext


def test_concrete_topics_and_read_only_query():
    mqtt = DETAILS["cloud_mqtt"]
    topics = mqtt["topics"]["subscribe"]
    assert len(topics) == 5
    assert all("#" not in topic and "+" not in topic for topic in topics)
    assert mqtt["initial_query"]["plaintext_json"] == '{"commandType":1027,"value":0}'
    assert mqtt["authentication"]["username"] == "eufy_<user_id>"
    assert mqtt["brokers"]["port"] == 8789
    assert SPEC["mqtt"]["transport_security"] == "tls"
    assert len(SPEC["mqtt_topics"]) == 7


def test_telemetry_scaling_state_steps_and_accessory_codes():
    observed = DETAILS["local_control_observed"]
    fields = observed["telemetry_fields"]
    assert fields["1001"]["progress"]["scale"] == 0.01
    assert 10000 * fields["1001"]["progress"]["scale"] == 100
    assert fields["1001"]["time"]["unit"] == "s"
    assert fields["1001"]["totalTime"]["unit"] == "s"
    assert 7820 * fields["1100"]["leftInk"]["scale"] == 78.2
    assert fields["1100"]["ink_colorSort"] == list("CMYKWG")
    assert fields["1100"]["expirationTimestamp"]["unit"] == "s"
    assert fields["1100"]["distanceExpiration"]["unit"] == "d"
    assert fields["1105"]["height"]["unit"] == "mm"
    assert fields["1118"]["plateType"] == {
        0: "no bed detected",
        1: "Standard Flatbed",
        2: "Mini Flatbed",
        3: "Rotary",
    }
    assert fields["1153"]["attType"] == {
        0: "no accessory detected",
        1: "Mini Flatbed",
        2: "Standard Flatbed",
        4: "Rotary",
    }
    states = observed["status_model"]["state_steps"]
    assert states["5/23"] == "enhanced clean (about three minutes)"
    assert states["5/24"] == "45-minute deep clean"
    assert states["4/7"] == "camera bed scan"
    assert states["6/1"] == "firmware update"
    for pair in observed["status_model"]["unmapped_pairs"]:
        assert pair not in states


def crc16_xmodem(data):
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            else:
                crc = (crc << 1) & 0xFFFF
    return crc


def build_aa_bb_record(frame_type, index, position, payload):
    body = (
        bytes((frame_type, index))
        + position.to_bytes(4, "little")
        + len(payload).to_bytes(4, "little")
        + payload
    )
    return b"\xaa\xbb" + body + crc16_xmodem(body).to_bytes(2, "little")


def test_p2p_frame_profiles_and_aa_bb_crc_vector():
    capture = DETAILS["p2p_capture"]
    assert capture["ma"]["variants"]["studio_write"] == {
        "M3": 1,
        "M4": 1,
        "M5": 2,
        "M6": 4,
        "M7": "0x46",
        "header_bytes": 64,
        "opaque_header": "48 bytes after the timestamp remain incompletely decoded.",
    }
    assert capture["ma"]["variants"]["printer_read"]["header_bytes"] == 24
    assert capture["ma"]["variants"]["printer_read"]["M6"] == 5
    assert capture["validated_counts"]["ma_frames"] == 6318
    assert capture["validated_counts"]["aa_bb_crc_valid"] == 66

    vector = capture["aa_bb"]["synthetic_vector"]
    crc_input = bytes.fromhex(vector["crc_input_hex"])
    assert crc16_xmodem(crc_input) == int(vector["expected_crc16"], 0)
    record = build_aa_bb_record(1, 1, 0, bytes.fromhex("01 02 03"))
    assert record == bytes.fromhex(vector["frame_hex"])
    assert record[2:] == crc_input + bytes.fromhex("a5 ff")


def test_offline_ap_and_quality_claims_stay_bounded():
    ap = DETAILS["offline_ap_mode"]
    assert ap["entry"] == "Press the printer power button three times quickly."
    assert "bound accounts" in ap["account_requirement"]
    assert ap["captured_ap_open_values"] == [0]
    assert ap["verification"] == "reported"

    quality = DETAILS["app_print_settings"]
    assert quality["official_max_resolution_dpi"] == 1440
    assert quality["editor_img_quality_values"] == [100, 200, 300]
    assert "not DPI values" in quality["warning"]


def test_firmware_offer_is_metadata_only_and_capture_status_is_explicit():
    feature = SPEC["features"][0]
    assert feature["type"] == "firmware_update"
    dfu = feature["dfu"]
    assert dfu["mechanisms"] == ["vendor_cloud"]
    assert "375,210,400" in dfu["image"]["notes"]
    assert "bf22b2b33c4f3ed9c032e4850920de90" in dfu["image"]["notes"]
    assert "7bfcbca602dc3e2e03d5eca6a6b6adbab5f47b7be7d25c0e1740b674531be74b" in dfu["image"]["notes"]
    assert "not been decrypted, installed or accepted" in dfu["image"]["notes"]
    assert dfu["recovery"]["interrupted"] == "unknown"
    assert SPEC["device"]["testing"]["status"] == "untested"
    assert SPEC["device"]["testing"]["detail"] == "capture-verified"
