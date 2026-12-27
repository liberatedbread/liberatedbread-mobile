"""Independent SugarFur packet rendering and remote-reply vectors."""

import colorsys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/sugarfur-lightdj.yaml").read_text(encoding="utf-8")
)
SERVICE = SPEC["services"][0]
WRITE = SERVICE["characteristics"][0]
COMMANDS = WRITE["commands"]
WIDTHS = {"uint8": 1, "uint16": 2, "uint24": 3, "uint32": 4}


def render(name, **values):
    command = COMMANDS[name]
    if "value" in command:
        return bytes(command["value"])
    output = bytearray()
    for item in command["template"]:
        if isinstance(item, int):
            output.append(item)
            continue
        key = item.strip("{}")
        parameter = command["parameters"][key]
        if parameter.get("auto") == "checksum":
            start = parameter.get("checksum_start", 1)
            value = (sum(output[start:]) + parameter.get("checksum_xor", 0)) & 0xFF
            output.append(value)
            continue
        value = values.get(key, parameter.get("default"))
        assert value is not None, (name, key)
        if parameter["type"] == "bytes":
            output.extend(value)
        else:
            output.extend(
                int(value).to_bytes(
                    WIDTHS[parameter["type"]],
                    parameter.get("endianness", "little"),
                )
            )
    return bytes(output)


def test_power_and_query_vectors():
    assert render("turn_on").hex(" ") == (
        "00 01 80 00 00 0d 0e 0b 3b 23 00 00 00 00 00 00 00 32 00 00 90"
    )
    assert render("turn_off").hex(" ") == (
        "00 02 80 00 00 0d 0e 0b 3b 24 00 00 00 00 00 00 00 32 00 00 91"
    )
    assert render("state_query").hex(" ") == "00 00 80 00 00 04 05 0a 81 8a 8b 96"
    assert render("query_remote_mode").hex(" ") == (
        "00 06 80 00 00 04 05 0a 2b 2c 2d 84"
    )


def test_hsv_red_green_blue_and_sequence_checksum_equivalence():
    expected = {
        0x78: "00 00 80 00 00 0d 0e 0b 3b a1 78 64 64 00 00 00 00 00 00 00 c2",
        0x3C: "00 00 80 00 00 0d 0e 0b 3b a1 3c 64 64 00 00 00 00 00 00 00 86",
        0x00: "00 00 80 00 00 0d 0e 0b 3b a1 00 64 64 00 00 00 00 00 00 00 4a",
    }
    for hue, packet_hex in expected.items():
        assert render("set_hsv", hue=hue, saturation=100, brightness=100).hex(
            " "
        ) == packet_hex

    packet = render(
        "set_hsv", sequence=0x5A, hue=0x3C, saturation=100, brightness=100
    )
    assert packet[-1] == sum(packet[8:-1]) & 0xFF


def test_hue_14_requires_rgb_rounding_and_reconversion():
    red, green, blue = 255, 60, 0
    recovered_hue, _, _ = colorsys.rgb_to_hsv(
        red / 255, green / 255, blue / 255
    )
    recovered_hue *= 360
    assert round(recovered_hue, 4) == 14.1176
    emitted = int(((240 - recovered_hue) % 360) // 2)
    direct = int(((240 - 14) % 360) // 2)
    assert emitted == 0x70
    assert direct == 0x71


def test_effect_and_music_vectors():
    effect = render("set_effect", sequence=3, effect=1, speed=50, brightness=100)
    assert effect.hex(" ") == "00 03 80 00 00 05 06 0b 42 01 32 64 d9"

    music = render(
        "set_music",
        mode=1,
        color1_r=255,
        color1_g=0,
        color1_b=0,
        color2_r=0,
        color2_g=0,
        color2_b=255,
        sensitivity=66,
        brightness=64,
    )
    assert music.hex(" ") == (
        "00 00 80 00 00 0d 0e 0b 73 01 27 01 ff 00 00 00 00 ff 42 40 1c"
    )
    disabled = render("music_off")
    assert disabled[9] == 0
    assert disabled[-1] == sum(disabled[8:-1]) & 0xFF


def test_scene_is_107_bytes_with_30_colors_and_raw_checksum():
    colors = [(255, 0, 0), (0, 255, 0), (0, 0, 255)] + [(0, 0, 0)] * 27
    raw_colors = bytes(channel for color in colors for channel in color)
    packet = render("set_scene", sequence=5, colors=raw_colors, animation=1, brightness=100)
    assert len(packet) == 107
    assert packet[8:11] == bytes((0x59, 0x00, 0x63))
    assert packet[11:20] == bytes.fromhex("ff 00 00 00 ff 00 00 00 ff")
    assert packet[101:106] == bytes((0x00, 0x1E, 0x01, 0x64, 0x00))
    assert packet[-1] == sum(packet[8:-1]) & 0xFF == 0x3C


def test_remote_modes_and_reply_layout():
    expected = {1: (7, 0x35), 2: (8, 0x36), 3: (9, 0x37)}
    for mode, (sequence, checksum) in expected.items():
        packet = render("set_remote_mode", sequence=sequence, mode=mode)
        assert len(packet) == 24
        assert packet[9] == mode
        assert packet[-1] == checksum

    reply = bytes.fromhex(
        "04 46 80 00 00 0e 0f 15 2b 02 00 00 00 00 00 00 1a 00 00 00 11 58"
    )
    characteristic = SERVICE["characteristics"][1]
    assert len(reply) == 22
    assert reply[characteristic["format_match"]["offset"]] == characteristic[
        "format_match"
    ]["value"]
    fields = {field["name"]: field for field in characteristic["format"]}
    assert fields["raw_length"]["values"] == {14: "remote reply"}
    assert fields["raw_length_plus_one"]["values"] == {15: "remote reply"}
    assert fields["cmd_id"]["values"] == {21: "binary remote reply"}
    assert fields["opcode"]["values"] == {43: "remote mode (0x2b)"}
    assert fields["mode"]["values"][reply[9]] == "any remote"


def test_mtu_23_plain_slices_and_command_surface():
    scene = render(
        "set_scene",
        sequence=5,
        colors=bytes(90),
        animation=1,
        brightness=100,
    )
    scene_slices = [scene[index : index + 20] for index in range(0, len(scene), 20)]
    assert [len(part) for part in scene_slices] == [20, 20, 20, 20, 20, 7]
    assert b"".join(scene_slices) == scene
    power = render("turn_on")
    assert [len(part) for part in (power[:20], power[20:])] == [20, 1]
    remote = render("set_remote_mode", mode=1)
    assert [len(part) for part in (remote[:20], remote[20:])] == [20, 4]
    assert "set_wiring" not in COMMANDS
    assert SPEC["device"]["testing"]["status"] == "untested"
