"""Independent Adaprox/Tuya v3 vectors; no hardware or real credentials."""

from __future__ import annotations

import hashlib
import struct
from datetime import datetime, timedelta, timezone
from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs" / "devices" / "adaprox-fingerbot.yaml"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
TEXT = SPEC_PATH.read_text(encoding="utf-8")


def crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xA001 if crc & 1 else 0)
    return crc


def varint(value: int) -> bytes:
    assert value >= 0
    encoded = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        encoded.append(byte | (0x80 if value else 0))
        if not value:
            return bytes(encoded)


def fragment(envelope: bytes, protocol_nibble: int, mtu: int = 20) -> list[bytes]:
    writes = []
    packet_number = 0
    offset = 0
    while offset < len(envelope):
        header = bytearray(varint(packet_number))
        if packet_number == 0:
            header += varint(len(envelope))
            header.append(protocol_nibble)
        part = envelope[offset : offset + mtu - len(header)]
        writes.append(bytes(header) + part)
        offset += len(part)
        packet_number += 1
    return writes


def dp_value(dp_id: int, raw: int) -> bytes:
    return bytes([dp_id, 0x02, 0x04]) + struct.pack(">i", raw)


def test_crc16_modbus_standard_check_and_big_endian_append():
    vectors = SPEC["protocol_details"]["tuya_ble_v3"]["test_vectors"]
    assert crc16_modbus(vectors["crc16_modbus"]["input_ascii"].encode()) == 0x4B37
    assert vectors["crc16_modbus"]["expected_hex"] == "4b37"

    meaningful = struct.pack(">IIHH", 1, 0, 0, 0)
    assert crc16_modbus(meaningful) == 0x9269
    assert (meaningful + struct.pack(">H", crc16_modbus(meaningful))).hex() == (
        "0000000100000000000000009269"
    )


def test_frozen_device_info_crypto_and_two_fragment_vector():
    vector = SPEC["protocol_details"]["tuya_ble_v3"]["test_vectors"][
        "device_info"
    ]
    local_key = vector["local_key_ascii"].encode("ascii")
    secret = local_key[:6]
    assert secret == vector["secret_ascii"].encode("ascii")
    login_key = hashlib.md5(secret, usedforsecurity=False).digest()  # noqa: S324
    assert login_key.hex() == vector["login_key_md5_hex"]

    meaningful = struct.pack(
        ">IIHH",
        vector["sequence"],
        vector["response_to"],
        int(vector["function"], 0),
        0,
    )
    plaintext = meaningful + struct.pack(">H", crc16_modbus(meaningful))
    assert plaintext.hex() == vector["plaintext_with_crc_hex"]
    padded = plaintext + bytes((-len(plaintext)) % 16)
    assert padded == plaintext + bytes.fromhex(vector["zero_padding_hex"])

    iv = bytes.fromhex(vector["iv_hex"])
    encryptor = Cipher(algorithms.AES(login_key), modes.CBC(iv)).encryptor()
    ciphertext = encryptor.update(padded) + encryptor.finalize()
    envelope = bytes([vector["security_flag"]]) + iv + ciphertext
    assert envelope.hex() == vector["expected_encrypted_envelope_hex"]

    writes = fragment(envelope, int(vector["community_fragment_nibble"], 0))
    assert [len(write) for write in writes] == vector["gatt_write_lengths"] == [20, 17]
    assert writes[0].endswith(iv)
    assert writes[1].startswith(b"\x01")
    assert b"".join(writes).hex() == vector["expected_concatenated_writes_hex"]
    assert b"".join(writes).hex() == (
        "00213004000102030405060708090a0b0c0d0e0f"
        "01f8bc69d43b1f0e3bf28ac34ec4aa2723"
    )

    vendor_writes = fragment(envelope, int(vector["vendor_fragment_nibble"], 0))
    assert vendor_writes[0][2] == 0x20
    assert writes[0][2] == 0x30
    assert vendor_writes[0][3:] == writes[0][3:]
    assert vendor_writes[1] == writes[1]


def test_varint_fragmentation_is_independent_of_zero_padding():
    envelope = bytes(range(256)) + bytes(44)
    writes = fragment(envelope, 0x30)
    assert len(envelope) == 300
    assert writes[0][:4] == bytes.fromhex("00 ac 02 30")
    assert len(writes[0]) == 20
    assert varint(128) == bytes.fromhex("80 01")

    rebuilt = bytearray()
    for index, write in enumerate(writes):
        cursor = 0
        packet_number = 0
        shift = 0
        while True:
            byte = write[cursor]
            cursor += 1
            packet_number |= (byte & 0x7F) << shift
            shift += 7
            if not byte & 0x80:
                break
        assert packet_number == index
        if index == 0:
            declared = 0
            shift = 0
            while True:
                byte = write[cursor]
                cursor += 1
                declared |= (byte & 0x7F) << shift
                shift += 7
                if not byte & 0x80:
                    break
            assert declared == len(envelope)
            cursor += 1
        rebuilt += write[cursor:]
    assert bytes(rebuilt) == envelope


def test_every_listed_product_has_one_of_five_bounded_layouts():
    high = [112, 113, 114, 115]
    expected = {
        "original_tenths": (["ltak7e1p"], 111, high, 0.1, 0, 100),
        "adaprox_low_schedule": (["y6kttvd6", "cboqjxan"], 3, [4, 5, 6, 7], 0.1, 2, 100),
        "high_schedule_tenths": (
            ["yrnk7mnn", "0kwnjypz", "1ncfaxuy", "d0lu1tmp"], 111, high, 0.1, 2, 100,
        ),
        "high_schedule_seconds": (
            ["5xhbk964", "ycgwjtmb", "nvr2rocq", "01l4zn6x", "bnt7wajf"], 111, high, 1, 0, 10,
        ),
        "plus_seconds": (["blliqpsj", "neq16kgd"], 111, high, 1, 0, 10),
    }
    variants = [v["identification"]["product_id"] for v in SPEC["device"]["variants"]]
    listed = [pid for row in expected.values() for pid in row[0]]
    assert len(listed) == len(set(listed)) == 14
    assert sorted(variants) == sorted(listed)
    layouts = SPEC["protocol_details"]["dp_layouts"]
    with_products = {
        name for name, layout in layouts.items()
        if "applies_to_product_ids" in layout and "sustain_dp" in layout
    }
    assert with_products == set(expected)
    for layout_name, (product_ids, timer, weeks, scale, raw_min, raw_max) in expected.items():
        layout = layouts[layout_name]
        assert layout["applies_to_product_ids"] == product_ids
        assert layout["timer_dp"] == timer
        assert layout["week_program_dps"] == weeks
        sustain = layout["sustain_dp"]
        assert sustain["id"] == 10
        assert sustain["scale"] == scale
        assert (sustain["raw_min"], sustain["raw_max"]) == (raw_min, raw_max)
        assert sustain["decoded_max"] == 10
        assert sustain["unit"] == "s"

    # The vendor table and ha_tuya_ble differ tenfold here; neither may win silently.
    conflict = layouts["high_schedule_seconds"]["sustain_scale_conflict"]
    assert conflict["product_ids"] == ["5xhbk964", "nvr2rocq", "bnt7wajf"]
    assert (conflict["vendor_app_scale"], conflict["community_scale"]) == (1, 0.1)
    assert "unresolved" in conflict["notes"]

    common = layouts["common"]
    assert common["action_dp"]["id"] == 2
    assert common["action_dp"]["mode_dependent"] == {
        0: "Attended push/click in push mode",
        1: "Switch on/off in switch mode",
        2: "Start/stop program in program mode",
    }
    assert common["tap_enable_dp"]["id"] == 17
    assert common["tap_enable_dp"]["reported_product_ids"] == [
        "ltak7e1p",
        "blliqpsj",
        "neq16kgd",
    ]
    assert common["mode_dp"]["id"] == 8
    assert common["mode_dp"]["program_mode_product_ids"] == ["neq16kgd", "blliqpsj"]
    assert "erases every stored schedule" in common["mode_dp"]["notes"]
    assert common["click_dp"]["id"] == 101
    assert "never both" in common["press_selection"]["rule"]
    assert common["down_movement_dp"]["id"] == 9
    assert common["down_movement_dp"]["min"] == 51
    assert common["up_movement_dp"]["id"] == 15
    assert common["battery_dp"]["id"] == 12
    original_alternative = layouts["original_tenths"]["alternative_click_dp"]
    assert original_alternative["id"] == 101
    assert "on ltak7e1p" in original_alternative["scope"]
    assert "issue #9" in original_alternative["scope"]
    assert "Not a second write after DP2" in original_alternative["scope"]
    assert "manual_control_dp" not in layouts["plus_seconds"]
    assert layouts["plus_seconds"]["loop_dp"]["id"] == 121


def test_dp_scaling_and_raw_schedule_vectors():
    layouts = SPEC["protocol_details"]["dp_layouts"]
    examples = layouts["dp_examples"]
    assert examples["push"]["record_hex"] == "02010101"
    assert "attended push in push mode" in examples["push"]["decode"]
    assert examples["original_alternative_click"]["record_hex"] == "65010101"
    assert "original ltak7e1p" in examples["original_alternative_click"]["decode"]
    assert "click" not in examples
    assert "toggle" not in examples
    assert dp_value(10, 50).hex() == examples["original_sustain_5_seconds"][
        "record_hex"
    ]
    assert 50 * layouts["original_tenths"]["sustain_dp"]["scale"] == 5
    assert dp_value(10, 5).hex() == examples["plus_sustain_5_seconds"][
        "record_hex"
    ]
    assert 5 * layouts["plus_seconds"]["sustain_dp"]["scale"] == 5

    timer = layouts["raw_timer"]["synthetic_vector"]
    encoded_timer = bytes([timer["operation"]]) + struct.pack(">I", timer["seconds"])
    assert len(encoded_timer) == layouts["raw_timer"]["length_bytes"] == 5
    assert encoded_timer.hex() == timer["expected_hex"] == "010000012c"

    week = layouts["week_program"]["synthetic_vector"]
    encoded_week = bytes(
        [
            week["operation"],
            int(week["days_enable_hex"], 16),
            week["hour"],
            week["minute"],
            week["second"],
        ]
    )
    assert len(encoded_week) == layouts["week_program"]["length_bytes"] == 5
    assert encoded_week.hex() == week["expected_hex"] == "0181061e00"
    assert "unverified" in layouts["week_program"]["days_enable"]
    day_bits = layouts["week_program"]["day_bits"]
    assert day_bits == {
        "sunday": 0x80, "monday": 0x40, "tuesday": 0x20, "wednesday": 0x10,
        "thursday": 0x08, "friday": 0x04, "saturday": 0x02,
    }
    enable = layouts["week_program"]["enable_bit"]
    assert enable == 0x01
    assert day_bits["sunday"] | enable == int(week["days_enable_hex"], 16)
    weekdays = layouts["week_program"]["weekday_vector"]
    mask = sum(bit for day, bit in day_bits.items() if day not in ("saturday", "sunday"))
    encoded = bytes([
        weekdays["operation"], mask | enable, weekdays["hour"], weekdays["minute"], weekdays["second"],
    ])
    assert encoded.hex() == weekdays["expected_hex"] == "017d071e00"


def test_loop_program_and_clock_reply_vectors():
    layouts = SPEC["protocol_details"]["dp_layouts"]
    loop = layouts["loop_program"]
    assert loop["applies_to_product_ids"] == layouts["plus_seconds"]["applies_to_product_ids"]
    vector = loop["synthetic_vector"]
    encoded = struct.pack(">HBB", vector["repeat"], vector["rest_position"], len(vector["steps"]))
    for step in vector["steps"]:
        encoded += struct.pack(">BH", step["position"], step["delay_s"])
    assert encoded.hex() == vector["expected_hex"] == "0003000250000500000a"
    assert loop["empty_program_hex"] == "ffffff00"

    clock = SPEC["protocol_details"]["tuya_ble_v3"]["clock_replies"]
    vectors = clock["synthetic_vectors"]
    zone = struct.pack(">h", -500)
    assert vectors["time_0x8011_hex"] == (b"1700000000000" + zone).hex()
    utc = datetime.fromtimestamp(1700000000, tz=timezone.utc)
    local = utc.astimezone(timezone(timedelta(hours=-5)))

    def fields(when, weekday):
        parts = [when.year % 100, when.month, when.day, when.hour, when.minute, when.second, weekday]
        return (bytes(parts) + zone).hex()

    # Sunday = 0 in UTC versus Monday = 0 in local time: both recorded, neither chosen.
    assert vectors["time_0x8012_vendor_app_hex"] == fields(utc, utc.isoweekday() % 7)
    assert vectors["time_0x8012_community_hex"] == fields(local, local.weekday())
    assert "Neither has been checked" in clock["0x8012_conflict"]


def test_identify_only_gatt_scope_and_attended_actuation():
    assert SPEC["device"]["integration"] == "identify_only"
    assert SPEC["device"]["testing"]["status"] == "untested"
    discovery = SPEC["device"]["discovery"]
    assert "methods" not in discovery
    assert "Manual selection is required" in discovery["none"]
    assert "not an Adaprox Fingerbot" in discovery["none"]
    assert set(SPEC["device"]["identification"]) == {"notes"}
    advertisement = SPEC["protocol_details"]["tuya_ble_v3"]["advertisement"]
    assert advertisement["automatic_spec_selection"] is False
    assert advertisement["product_identity"] is False
    # A type-0 frame names the product, but only as a hint: nothing is recorded from hardware.
    assert advertisement["service_data_identifies_product"] is True
    assert "Type 0" in advertisement["service_data_layout"]
    assert "no real Fingerbot advertisement has been recorded" in " ".join(
        advertisement["notes"].split()
    )
    services = SPEC["services"]
    assert len(services) == 1
    service = services[0]
    assert service["uuid"] == "00001910-0000-1000-8000-00805f9b34fb"
    assert service["verification"] == "reported"
    characteristics = {c["uuid"]: c for c in service["characteristics"]}
    assert set(characteristics) == {
        "00002b11-0000-1000-8000-00805f9b34fb",
        "00002b10-0000-1000-8000-00805f9b34fb",
    }
    commands = characteristics["00002b11-0000-1000-8000-00805f9b34fb"][
        "commands"
    ]
    assert "inverse of the last reported value to ONE BOOL" in commands["press"]["description"]
    assert "Never send both" in commands["press"]["description"]
    assert "DP2 BOOL write in program mode" in commands["program_action"]["description"]
    assert "never an extra write after DP2" in commands["press_original_alternative"]["description"]
    for name in (
        "press",
        "toggle",
        "program_action",
        "press_original_alternative",
        "set_mode",
        "set_movement",
        "set_sustain",
        "set_timer",
        "set_week_program",
        "set_loop",
        "ota_transfer",
    ):
        flagged = name == "ota_transfer"
        assert bool(commands[name].get("advanced")) is flagged
        assert len(commands[name]["advanced_reason" if flagged else "notes"]) > 40
        assert "value" not in commands[name]
        assert "template" not in commands[name]
        assert commands[name]["verification"] == "reported"

    assert "0000fd50-0000-1000-8000-00805f9b34fb" not in TEXT
    assert "3yqdo5yt" not in TEXT
    assert "xhf790if" not in TEXT
    legacy = SPEC["protocol_details"]["legacy_asb_abb_plaintext"]
    assert legacy["framing"] == "ASCII '*' || code || payload || '$' (literal form: *<code><payload>$)"
    assert "not SwitchBot" in legacy["notes"]
    assert "not the Tuya encrypted DP protocol" in legacy["notes"]
