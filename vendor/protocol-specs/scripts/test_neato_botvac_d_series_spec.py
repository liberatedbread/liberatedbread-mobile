# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Independent checks of the Neato Botvac Connected / D3-D7 serial spec.

The SKey derivation is transcribed from the spec's own prose using only the
standard library and checked against the spec's vectors; no project code is
imported. Fixed serial requests are checked byte-for-byte against their text
form, and the safety/scope boundaries the spec promises are pinned.
"""

from __future__ import annotations

from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs" / "devices" / "neato-botvac-d-series.yaml"
DOC_PATH = ROOT / "docs" / "devices" / "neato-botvac-d-series.md"


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def serial(spec) -> dict:
    return spec["protocol_details"]["neato_serial"]


@pytest.fixture(scope="module")
def messages(spec) -> dict:
    return {message["name"]: message for message in spec["bus"]["messages"]}


def _hex(text: str) -> bytes:
    return bytes(int(part, 16) for part in text.split())


def rc4_keystream(key: bytes, length: int) -> bytes:
    state = list(range(256))
    j = 0
    for i in range(256):
        j = (j + state[i] + key[i % len(key)]) & 0xFF
        state[i], state[j] = state[j], state[i]
    i = j = 0
    out = bytearray()
    for _ in range(length):
        i = (i + 1) & 0xFF
        j = (j + state[i]) & 0xFF
        state[i], state[j] = state[j], state[i]
        out.append(state[(state[i] + state[j]) & 0xFF])
    return bytes(out)


def mac_from_serial_value(value: str) -> str:
    comma = value.index(",")
    mac = value[comma + 1 : comma + 13]
    if len(mac) != 12:
        raise ValueError("serial value has no 12-character MAC field")
    return mac


def derive_skey(key: bytes, mac: str) -> str:
    stream = rc4_keystream(key, 12)
    body = "".join(f"{k ^ ord(c):02x}" for k, c in zip(stream, mac, strict=True))
    return body + body[6]


def test_skey_keystream_matches_the_published_key(serial):
    skey = serial["skey"]
    key = _hex(skey["rc4_key_hex"])
    assert len(key) == 11
    assert rc4_keystream(key, 12) == _hex(skey["keystream_hex"])


def test_skey_vectors_reproduce(serial):
    skey = serial["skey"]
    key = _hex(skey["rc4_key_hex"])
    vectors = skey["test_vectors"]
    assert len(vectors) >= 3
    for vector in vectors:
        mac = mac_from_serial_value(vector["serial_number_value"])
        assert mac == vector["mac12"]
        derived = derive_skey(key, mac)
        assert derived == vector["skey"]
        assert len(derived) == skey["length_chars"] == 25


def test_skey_is_case_sensitive_on_the_mac(serial):
    vectors = {v["mac12"]: v["skey"] for v in serial["skey"]["test_vectors"]}
    assert vectors["00005e005301"] != vectors["00005E005301"]


def test_vectors_use_documentation_macs_only(serial):
    for vector in serial["skey"]["test_vectors"]:
        mac = vector["mac12"].lower()
        assert mac.startswith("00005e0053") or mac == "0" * 12


def test_fixed_requests_are_the_text_plus_lf(serial, messages):
    fixed = serial["fixed_requests"]
    for name, text in fixed.items():
        assert name in messages, f"{name} has no bus message"
        assert _hex(messages[name]["request"]) == (text + "\n").encode("ascii")
    # Every message with a literal request is in the text table too.
    with_bytes = {n for n, m in messages.items() if m.get("request")}
    assert with_bytes == set(fixed)


def test_framing_constants(spec, serial):
    link = spec["bus"]["link"]
    assert link["type"] == "uart"
    assert link["baud"] == 115200
    assert link["framing"] == "8N1"
    assert serial["response_terminator"] == "0x1a"
    assert spec["bus"]["checksum"]["algorithm"] == "none"


def test_moving_and_power_commands_are_advanced_with_reasons(messages):
    must = [
        "set_event_manual_drive",
        "set_motor_wheels",
        "set_motor_wheels_enable",
        "set_motor_brush_vacuum",
        "test_mode_on",
        "set_system_mode_shutdown",
        "set_system_mode_power_cycle",
        "maintenance_writes",
    ]
    for name in must:
        message = messages[name]
        assert message.get("advanced") is True, name
        assert message.get("advanced_reason", "").strip(), name


def test_stop_and_locate_paths_are_never_gated(messages):
    for name in ("locate", "set_motor_wheels_stop", "test_mode_off", "clean_stop"):
        assert not messages[name].get("advanced"), name


def test_wheel_limits_are_declared(serial):
    limits = serial["parameter_limits"]
    assert limits["wheel_distance_mm"]["min"] == -10000
    assert limits["wheel_distance_mm"]["max"] == 10000
    assert limits["wheel_speed_mm_s"]["max"] == 300


def test_https_surface_stays_bounded(spec):
    endpoints = spec["http_endpoints"]
    assert [(e["method"], e["path"]) for e in endpoints] == [("GET", "/info")]
    assert endpoints[0]["status"] == "unverified"
    identification = spec["device"].get("identification") or {}
    assert "default_port" not in identification
    assert "none" in spec["device"]["discovery"]


def test_scope_and_honesty_flags(spec):
    device = spec["device"]
    assert device["testing"]["status"] == "untested"
    assert device["protocol"] == "uart"
    assert device["integration"] == "identify_only"
    assert spec["local_access"]["status"] == "bridge_hardware"
    assert all(m["verified"] is False for m in device["setup"]["methods"])
    assert device["setup"]["factory_reset"]["applicable"] == "unknown"


def test_vacuula_is_a_link_not_a_documented_surface(spec):
    urls = {link["url"] for link in spec["helpful_urls"]}
    assert "https://github.com/vacuula/vacuula" in urls
    assert "vacuula" not in str(spec.get("http_endpoints"))


def test_guide_states_the_bridge_requirement():
    guide = " ".join(DOC_PATH.read_text(encoding="utf-8").split())
    assert "ESP32" in guide
    assert "115200" in guide
    assert "SKey" in guide
    assert "Vacuula" in guide or "vacuula" in guide
