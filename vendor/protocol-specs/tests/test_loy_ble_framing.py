"""LOY AA55 control vectors, and the bare frame every LOY transport sends."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
DEVICES = ROOT / "device-specs" / "devices"


def load(name):
    return yaml.safe_load((DEVICES / f"{name}.yaml").read_text(encoding="utf-8"))


def aa55(sequence, command_type, payload):
    frame = bytearray.fromhex("aa 55 ff ff")
    frame += (len(payload) + 6).to_bytes(2, "little")
    frame += sequence.to_bytes(2, "little")
    frame += bytes([0xC1, command_type])
    frame += payload
    frame += (sum(frame) & 0xFFFF).to_bytes(2, "little")
    return bytes(frame)


def test_device_information_audit_vector_has_no_outer_record_prefix():
    spec = load("autobaba-led-backpack")
    details = spec["protocol_details"]["panel_discovery"]
    expected = bytes.fromhex(details["source_derived_query_hex"])
    encoded = aa55(
        1,
        0x03,
        bytes.fromhex("0a 00 1b 00 04 00 06 00"),
    )
    assert encoded == expected
    assert len(encoded) == 20
    assert int.from_bytes(encoded[4:6], "little") == len(encoded) - 6
    assert int.from_bytes(encoded[-2:], "little") == sum(encoded[:-2]) & 0xFFFF
    assert details["observed_reply"]["frame_bytes"] == 151


def test_brightness_audit_vectors_match_shared_tlv_layout():
    spec = load("autobaba-led-backpack")
    details = spec["protocol_details"]["brightness_write"]
    for sequence, level, key in (
        (2, 6, "set_6_example_hex"),
        (3, 7, "restore_7_example_hex"),
    ):
        assert aa55(sequence, 2, bytes([6, 2, 0, level])) == bytes.fromhex(details[key])


def test_loy_ble_writes_are_bare_frames_and_all_subscribe():
    for name in (
        "autobaba-led-backpack",
        "led-space",
        "nyan-bt-image-controller",
    ):
        spec = load(name)
        write = spec["services"][0]["characteristics"][1]
        assert write["uuid"] == "0000fff2-0000-1000-8000-00805f9b34fb"
        assert write["framing"]["length_prefix"] is False
        assert spec["initialization"][0] == {
            "characteristic": "0000fff1-0000-1000-8000-00805f9b34fb",
            "subscribe": True,
            "notes": spec["initialization"][0]["notes"],
        }
        brightness = write["commands"]["set_brightness"]
        assert "1-15" in brightness["description"]


def test_documented_power_on_is_the_bare_frame():
    frame = aa55(3, 2, bytes.fromhex("04 02 00 01")).hex(" ")
    for name in ("led-space", "nyan-bt-image-controller"):
        write = load(name)["services"][0]["characteristics"][1]
        notes = " ".join(write["notes"].split())
        assert f" is {frame}. " in notes
        guide = (ROOT / "docs" / "devices" / f"{name}.md").read_text(encoding="utf-8")
        assert f"`{frame}`" in guide
        assert f"10 00 {frame}" not in notes + guide


def test_led_space_probe_is_one_bare_frame():
    spec = load("led-space")
    probe = spec["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"]
    assert bytes.fromhex(probe) == aa55(1, 3, bytes.fromhex("0a 00"))
    udp = spec["protocol_details"]["popled_wifi_protocol"]["transport"]["udp"]
    assert udp["datagram_prefix"] == "none"
    assert udp["frames_per_datagram"] == 1
    # Read from the app, not heard from a panel.
    assert udp["verification"] == "reported"


def test_every_loy_panel_can_be_asked_for_power_and_brightness():
    readback = load("autobaba-led-backpack")["protocol_details"]["power_and_brightness_readback"]
    for name in ("led-space", "nyan-bt-image-controller"):
        commands = load(name)["services"][0]["characteristics"][1]["commands"]
        for command, key in (
            ("get_power_state", "get_power"),
            ("get_brightness", "get_brightness"),
        ):
            assert bytes(commands[command]["value"]) == bytes.fromhex(
                readback[key]["query_body_hex"]
            )
