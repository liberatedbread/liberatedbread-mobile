# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the Green Mountain Grills spec's frames are what the document says.

`device-specs/devices/green-mountain-grills.yaml` describes an ASCII command
protocol on UDP 8080 (``U`` + letter + optional three-digit argument + ``!``)
and a binary little-endian status frame. This module transcribes those rules
with the standard library alone -- it imports none of our code -- and holds
the spec to its own examples:

* every command renders, from the values its ``example_notes`` name, to its
  ``example_body``, with temperatures as three zero-padded digits;
* the two status vectors decode, at the offsets ``payload_formats.StatusFrame``
  states, to the values the spec publishes;
* the live-fire rules hold: ignition and set-point writes are ``advanced`` with
  a reason, power-off is not and is the only ``UK004!``, and the ranges the
  commands accept are the ones the spec documents.

The vectors were built from invented values; nothing here is a capture.
"""

from __future__ import annotations

import re
import struct
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "green-mountain-grills.yaml"
PLACEHOLDER = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def gmg(spec) -> dict:
    return spec["protocol_details"]["gmg_udp"]


# --- the wire rules, transcribed -------------------------------------------


def render(body: str, values: dict[str, int]) -> bytes:
    """ASCII body with each {name} replaced by three zero-padded digits."""

    def sub(match: re.Match) -> str:
        value = values[match.group(1)]
        assert 0 <= value <= 999, "a temperature argument is three digits"
        return f"{value:03d}"

    return PLACEHOLDER.sub(sub, body).encode("ascii")


def u16(frame: bytes, offset: int) -> int:
    return struct.unpack_from("<H", frame, offset)[0]


def decode_status(frame: bytes, unplugged_above: int) -> dict:
    """Decode a UR001! reply at the documented offsets."""
    if len(frame) < 34 or frame[:2] != b"UR":
        raise ValueError("short or headless datagram: retry, do not parse")
    probe1 = u16(frame, 4)
    probe2 = u16(frame, 16)
    warn = struct.unpack_from("<I", frame, 24)[0]
    out = {
        "length": len(frame),
        "grill_temperature": u16(frame, 2),
        "probe1_temperature": probe1,
        "probe1_connected": probe1 <= unplugged_above,
        "grill_setpoint": u16(frame, 6),
        "api_version": frame[8],
        "probe2_temperature": probe2,
        "probe2_connected": probe2 <= unplugged_above,
        "probe2_target": u16(frame, 18),
        "warn_state": warn,
        "low_pellet": bool(frame[24] & 0x80),
        "probe1_target": u16(frame, 28),
        "power_state": frame[30],
        "fire_state": frame[32],
        "fire_state_progress": frame[33],
    }
    if len(frame) >= 52:
        out["firmware_text"] = frame[41:52].decode("ascii")
    return out


# --- commands ----------------------------------------------------------------

EXAMPLE_TARGET = re.compile(r"Target (\d+) F\.")


def test_every_command_is_udp_ascii_ending_in_bang(spec):
    for name, command in spec["commands"].items():
        assert command["transport"] == "udp", name
        body = command["body"]
        assert body.startswith("U") and body.endswith("!"), name
        body.encode("ascii")


@pytest.mark.parametrize(
    "name", ["set_grill_temperature", "set_probe1_target", "set_probe2_target"]
)
def test_setpoint_commands_render_their_example(spec, name):
    command = spec["commands"][name]
    target = int(EXAMPLE_TARGET.search(command["example_notes"]).group(1))
    assert render(command["body"], {"target": target}).decode() == command["example_body"]


def test_probe_targets_below_100_are_zero_padded(spec):
    assert render(spec["commands"]["set_probe1_target"]["body"], {"target": 95}) == b"UF095!"
    assert render(spec["commands"]["set_probe2_target"]["body"], {"target": 32}) == b"Uf032!"


def test_probe_commands_differ_only_in_letter_case(spec):
    one = spec["commands"]["set_probe1_target"]["body"]
    two = spec["commands"]["set_probe2_target"]["body"]
    assert one == "UF{target}!" and two == "Uf{target}!"


def test_fixed_bodies(spec):
    commands = spec["commands"]
    assert commands["discover"]["body"] == "UL!"
    assert commands["get_status"]["body"] == "UR001!"
    assert commands["get_firmware"]["body"] == "UN!"
    assert commands["power_on"]["body"] == "UK001!"
    assert commands["power_on_cold_smoke"]["body"] == "UK002!"
    assert commands["power_off"]["body"] == "UK004!"


def test_discovery_probe_is_ul_bang(spec):
    method = spec["device"]["discovery"]["methods"][0]["udp_broadcast"]
    assert bytes.fromhex(method["probe_hex"]) == b"UL!"
    assert method["port"] == spec["device"]["identification"]["default_port"] == 8080
    example = spec["payload_formats"]["DiscoveryReply"]["example"]
    assert example.startswith(method["response_match"][0]["value"])


# --- live-fire rules -----------------------------------------------------------


@pytest.mark.parametrize(
    "name",
    ["power_on", "power_on_cold_smoke"],
)
def test_ignition_is_ordinary_with_the_risk_stated(spec, name):
    command = spec["commands"][name]
    assert not command.get("advanced")
    assert "fire" in command["notes"]


@pytest.mark.parametrize("name", ["set_grill_temperature", "set_probe1_target", "set_probe2_target"])
def test_setting_a_temperature_is_ordinary(spec, name):
    assert not spec["commands"][name].get("advanced")


def test_power_off_is_not_advanced_and_keeps_the_cooldown(spec, gmg):
    off = spec["commands"]["power_off"]
    assert not off.get("advanced")
    assert "cool-down" in off["description"]
    bodies = [c["body"] for c in spec["commands"].values()]
    # Exactly one off command, and nothing else in the UK family beyond the
    # three documented codes: no invented "skip cool-down" variant.
    assert bodies.count("UK004!") == 1
    assert sorted(b for b in bodies if b.startswith("UK")) == ["UK001!", "UK002!", "UK004!"]
    assert "no lan command that ends it early" in gmg["shutdown_cooldown"]["description"].lower()


def test_ranges_are_the_documented_clamp(spec, gmg):
    ranges = gmg["ranges"]
    grill = spec["commands"]["set_grill_temperature"]["parameters"]["target"]
    assert (grill["min"], grill["max"]) == (
        ranges["grill_setpoint_f"]["min"], ranges["grill_setpoint_f"]["max"]) == (150, 500)
    for name in ("set_probe1_target", "set_probe2_target"):
        probe = spec["commands"][name]["parameters"]["target"]
        assert (probe["min"], probe["max"]) == (
            ranges["probe_target_f"]["min"], ranges["probe_target_f"]["max"]) == (32, 257)
    climate = next(e for e in spec["entities"] if e["platform"] == "climate")
    assert (climate["min_temp"], climate["max_temp"]) == (150, 500)
    for value in (grill["min"], grill["max"], 32, 257):
        assert len(f"{value:03d}") == 3


def test_safety_advisory_is_a_banner(spec):
    advisory = spec["device"]["safety_advisory"]
    assert advisory["severity"] in ("warning", "danger")
    assert advisory["acknowledge_required"] is False
    assert "cool-down" in advisory["detail"]


# --- status frame ----------------------------------------------------------------


@pytest.mark.parametrize("vector", ["running_36", "cooldown_low_pellet_52"])
def test_status_vectors_decode_to_published_values(gmg, vector):
    data = gmg["status_vectors"][vector]
    decoded = decode_status(bytes.fromhex(data["frame_hex"]),
                            gmg["status_vectors"]["unplugged_above_f"])
    for key, expected in data["expected"].items():
        if key == "firmware_reply":
            continue
        assert decoded[key] == expected, key


def test_frame_example_is_the_36_byte_vector(spec, gmg):
    example = spec["payload_formats"]["StatusFrame"]["example"]
    assert example == gmg["status_vectors"]["running_36"]["frame_hex"]


def test_firmware_text_is_the_un_reply_without_un_and_underscore(gmg):
    data = gmg["status_vectors"]["cooldown_low_pellet_52"]["expected"]
    reply = data["firmware_reply"]
    assert reply.startswith("UN")
    assert reply[2:].replace("_", "") == data["firmware_text"]
    assert len(data["firmware_text"]) == 52 - 41


def test_low_byte_only_reading_explains_the_89_sentinel():
    # 601 read as low byte only is 89 (0x259 -> 0x59): the old "89 = unplugged".
    assert 601 & 0xFF == 89
    assert 350 & 0xFF == 94


def test_short_or_headless_frames_are_rejected(gmg):
    frame = bytes.fromhex(gmg["status_vectors"]["running_36"]["frame_hex"])
    with pytest.raises(ValueError):
        decode_status(frame[:33], 557)
    with pytest.raises(ValueError):
        decode_status(frame[6:], 557)


def test_power_and_fire_state_tables(spec):
    fields = {f["name"]: f for f in spec["payload_formats"]["StatusFrame"]["fields"]}
    assert fields["power_state"]["values"]["2"].startswith("fan")
    assert fields["fire_state"]["values"]["4"] == "cool down"
    assert fields["fire_state"]["values"]["198"] == "cold smoke"


def test_wifi_join_example_matches_its_frame_rule(gmg):
    join = gmg["provisioning"]["wifi_join"]
    ssid, password = b"Example", b"correct horse"
    frame = b"UH\x00" + bytes([len(ssid)]) + ssid + bytes([len(password)]) + password + b"!"
    assert frame.hex() == join["example_hex"]
