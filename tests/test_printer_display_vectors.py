"""Rebuild the worked examples of a group of printer, display and BLE session specs.

Each encoder below is written from the public description of the protocol, not
from the YAML, and must reproduce the bytes the spec states.
"""

import math
import struct
import zlib

import pytest
from catalogue import catalogue
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

CATALOGUE = catalogue()


def details(stem):
    return CATALOGUE[stem]["protocol_details"]


def commands(stem):
    spec = CATALOGUE[stem]
    found = dict(spec.get("commands") or {})
    for service in spec.get("services") or []:
        for characteristic in service.get("characteristics") or []:
            found.update(characteristic.get("commands") or {})
    return found


def fill(command, **values):
    if "value" in command:
        return bytes(command["value"])
    out = b""
    for part in command["template"]:
        if isinstance(part, int):
            out += bytes([part])
            continue
        name = part.strip("{}")
        value, declared = values[name], command["parameters"][name]
        if isinstance(value, bytes):
            out += value
        else:
            size = {"uint8": 1, "uint16": 2, "uint32": 4}[declared["type"]]
            if size > 1:
                assert "endianness" in declared, name
            out += value.to_bytes(size, declared.get("endianness", "little"))
    return out


def aes_block(key, block):
    return Cipher(algorithms.AES(key), modes.ECB()).encryptor().update(block)  # noqa: S305


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 7) & 0xFF if crc & 0x80 else crc << 1
    return crc


# --- PAX ---------------------------------------------------------------------


def test_pax_status_request_is_one_block_and_an_iv():
    example = details("pax-vape")["write_example"]
    request = commands("pax-vape")["request_status_update"]
    mask = (1 << 1 | 1 << 3).to_bytes(8, "little")
    plain = fill(request, **{f"mask_{i}": byte for i, byte in enumerate(mask)})
    assert plain == b"\xfe" + mask + bytes(7) == bytes.fromhex(example["plaintext_hex"])

    master = bytes.fromhex("f7c866c38f78753086293bd57dd32540")
    key = aes_block(master, example["serial"].encode() * 2)
    iv = bytes.fromhex(example["iv_hex"])
    # The first OFB keystream block is the encrypted IV.
    sealed = bytes(a ^ b for a, b in zip(plain, aes_block(key, iv), strict=True))
    assert key.hex() == example["device_key_hex"]
    assert (sealed + iv).hex() == example["written_hex"]


@pytest.mark.parametrize("name", ["set_heater_setpoint", "set_lock", "request_status_update"])
def test_pax_writes_are_filled_to_a_block(name):
    size = details("pax-vape")["write_padding"]["plaintext_multiple_of_bytes"]
    template = commands("pax-vape")[name]["template"]
    assert size == 16 and len(template) == size


# --- the TR display family ---------------------------------------------------


@pytest.mark.parametrize(
    ("stem", "padding"), [("shining-glasses", "filler"), ("magic-display", "zero")]
)
def test_ecb_command_channels_state_their_padding(stem, padding):
    channels = [
        c["encryption"]
        for s in CATALOGUE[stem]["services"]
        for c in s.get("characteristics") or []
        if "encryption" in c and (c.get("commands") or c.get("role") == "bulk")
    ]
    assert channels
    assert {c["padding"] for c in channels} == {padding}


# --- Even G1 -----------------------------------------------------------------


def test_even_g1_dark_screen():
    bmp = details("even-g1-glasses")["bmp"]
    example, choices = bmp["dark_screen_example"], bmp["image_choices"]
    width, height, stride = 576, 136, 72
    colours = {"white": b"\xff\xff\xff\x00", "black": bytes(4)}
    palette = b"".join(colours[name] for name in choices["palette_order"])
    assert choices["palette_order"][choices["lit_bit"]] == "white"
    size = stride * height
    head = b"BM" + struct.pack("<IHHI", 62 + size, 0, 0, 62)
    head += struct.pack("<IiiHHIIiiII", 40, width, height, 1, 1, 0, size, 0, 0, 0, 0) + palette
    dark = 0xFF if choices["palette_order"].index("black") else 0x00
    image = head + bytes([dark]) * size
    assert head.hex() == example["header_and_palette_hex"]
    assert len(image) == example["file_bytes"]
    assert math.ceil(len(image) / bmp["chunk_bytes"]) == example["chunks"]
    assert f"{zlib.crc32(bytes(bmp['storage_address']) + image):08x}" == example["crc32_hex"]


# --- SEEBlue -----------------------------------------------------------------


def test_seeblue_handshake_frame():
    session = details("seeblue-motorcycle-led")["session"]
    example = session["example"]
    command = commands("seeblue-motorcycle-led")[session["handshake"]["command"]]
    packet = fill(command, client_id=bytes.fromhex(example["client_id_hex"]))
    body = bytes([len(packet), session["message_index"]["first"], command["protocol_id"]]) + packet
    frame = b"\x95" + body + bytes([-sum(body) & 0xFF])
    assert frame.hex() == example["handshake_frame_hex"]
    assert len(frame) == frame[1] + 5
    assert sum(frame[1:]) % 256 == 0


# --- printers ----------------------------------------------------------------


def test_cat_printer_run_length_row():
    row = details("cat-printer")["run_length_row"]
    pixels = [1] * 10 + [0] * 374
    runs = []
    for pixel in pixels:
        if runs and runs[-1][0] == pixel and runs[-1][1] < 127:
            runs[-1][1] += 1
        else:
            runs.append([pixel, 1])
    payload = bytes(colour << 7 | count for colour, count in runs)
    head = bytes([0x51, 0x78, row["command_id"], 0, len(payload), 0])
    assert payload.hex() == row["example"]["payload_hex"]
    assert (head + payload + bytes([crc8(payload), 0xFF])).hex() == row["example"]["frame_hex"]


def test_cat_printer_flow_control_frames():
    flow = details("cat-printer")["flow_control"]
    for key, payload in (("pause_hex", b"\x10"), ("resume_hex", b"\x00")):
        frame = b"\x51\x78\xae\x01\x01\x00" + payload + bytes([crc8(payload), 0xFF])
        assert flow[key] == frame.hex()


@pytest.mark.parametrize("stem", ["cat-printer", "fichero-d11-printer"])
def test_job_steps_name_declared_commands(stem):
    known = commands(stem)
    for step in details(stem)["job_sequence"]["steps"]:
        command = known[step["command"]]
        for name, value in step.get("parameters", {}).items():
            declared = command["parameters"][name]
            assert declared["min"] <= value <= declared["max"]


def test_cat_printer_flags_name_real_variants():
    models = {v["model"] for v in CATALOGUE["cat-printer"]["device"]["variants"]}
    flags = details("cat-printer")["model_flags"]
    assert {*flags["new_kind"], *flags["problem_feeding"]} <= models


def test_badge_speed_and_mode_share_a_byte():
    byte = details("bluetooth-led-name-badge")["speed_mode_byte"]
    example = byte["example"]
    assert byte["speed"]["mask"] ^ byte["mode"]["mask"] == 0xFF
    assert example["speed"] <= byte["speed"]["max"]
    assert example["speed"] << 4 | example["mode"] == example["byte"]


def test_brother_ql_page_description():
    known = commands("brother-ql-1110nwb")
    page = fill(
        known["print_information"],
        flags=0x8E,
        media_type=0x0B,
        width_mm=102,
        length_mm=153,
        rows=300,
        page=0,
    )
    assert page == b"\x1biz" + struct.pack("<BBBBIBB", 0x8E, 0x0B, 102, 153, 300, 0, 0)
    assert fill(known["margin_amount"], dots=35) == b"\x1bid" + struct.pack("<H", 35)
    assert fill(known["invalidate"]) == bytes(200)
    assert fill(known["raster_line"], n=162, row=bytes(162)) == b"g\x00\xa2" + bytes(162)


def test_brother_pt_p910bt_margins():
    """Brother's pin table: left margin, print area, right margin, 560 pins."""
    pins = {3.5: (248, 48, 264), 6: (240, 64, 256), 9: (219, 106, 235), 12: (197, 150, 213)}
    pins |= {18: (155, 234, 171), 24: (112, 320, 128), 36: (45, 454, 61)}
    (feature,) = [
        f
        for f in CATALOGUE["brother-ptouch-cube"]["features"]
        if f["type"] == "image_upload" and f["variants"] == ["PT-P910BT"]
    ]
    assert feature["print_geometry"]["margin_origin"] == "first_bit"
    for tape in feature["media"]:
        left, area, right = pins[tape["width_mm"]]
        assert (tape["print_width_dots"], tape["right_margin_dots"]) == (area, right)
        assert left + area + right == feature["print_geometry"]["head_dots"]
