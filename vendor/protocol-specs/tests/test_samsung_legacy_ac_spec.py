# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the Samsung legacy AC spec's requests are what the document says.

`device-specs/devices/samsung-legacy-ac.yaml` states the generation-A wire
rule once: after the TLS handshake every message is one line of UTF-8 XML
ended by CR LF, requests carry no XML prologue, and a request is the
command's `body` with each `{name}` hole filled from its parameters
(XML-attribute-escaped). It also states the DUID rule (the Wi-Fi MAC,
upper-case hex, no separators), the greeting that tells generation A from
A0, and the OPTIONCODE bitmask with a worked example.

This module transcribes those rules with the standard library alone,
renders every command from the invented values its `example_notes`
describe and holds the result to the spec's own `example_body`, decodes the
spec's example replies with the parse rules `payload_formats` states, and
checks the generation-B REST bodies against their declared value lists --
the contract `tests/test_wemo_spec.py` keeps for the Wemo crypto.
"""

from __future__ import annotations

import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from xml.sax.saxutils import escape

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "samsung-legacy-ac.yaml"
DOC_PATH = REPO_ROOT / "docs" / "devices" / "samsung-legacy-ac.md"
HOLE = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")

UNIT_MAC = "00:00:5E:00:53:01"  # RFC 7042 documentation MAC
TOKEN = "11111111-2222-4333-8444-555555555555"  # invented

# Caller-supplied values for each command, matching its example_notes.
INVENTED = {
    "get_token": {},
    "auth_token": {"token": TOKEN},
    "device_list": {},
    "read_state": {},
    "turn_on": {},
    "turn_off": {},
    "set_hvac_mode": {"mode": "Cool"},
    "set_temperature": {"temperature": 24},
    "set_fan_mode": {"fan": "Mid"},
    "set_swing": {"direction": "SwingUD"},
    "set_preset": {"preset": "Quiet"},
    "provision_wifi": {"ssid": "ExampleNet", "password": "correct horse"},
}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def dplug(spec) -> dict:
    return spec["protocol_details"]["samsung_dplug"]


def duid_from_mac(mac: str) -> str:
    """protocol_details.samsung_dplug.duid, transcribed."""
    digits = mac.replace(":", "").replace("-", "")
    assert re.fullmatch(r"[0-9A-Fa-f]{12}", digits)
    return digits.upper()


def render(body: str, values: dict) -> str:
    """Fill each {name} hole with its value, escaped for an XML attribute."""

    def fill(match: re.Match) -> str:
        # The template supplies the double quotes; escape what would end them.
        return escape(str(values[match.group(1)]), {'"': "&quot;"})

    return HOLE.sub(fill, body)


def frame(line: str) -> bytes:
    """One request on the wire: UTF-8, no prologue, CR LF terminator."""
    assert not line.startswith("<?xml")
    assert "\r" not in line and "\n" not in line
    return line.encode("utf-8") + b"\r\n"


def parse_line(line: str) -> ET.Element:
    """payload_formats parse rule 1: strip an optional prologue, parse."""
    line = line.strip()
    if line.startswith("<?xml"):
        line = line[line.index("?>") + 2:].strip()
    return ET.fromstring(line)


def classify_greeting(line: str) -> str | None:
    """initialization: DPLUG-1.x is generation A, DRC-1.00 generation A0."""
    line = line.strip()
    if "DPLUG-1." in line:
        return "A"
    if line == "DRC-1.00":
        return "A0"
    return None


def option_features(code: int, bits: dict) -> set[str]:
    """option_code.rule: present when (code & mask) == mask."""
    return {
        name.split(" ")[0]
        for mask, name in bits.items()
        if code & int(mask) == int(mask)
    }


def test_duid_rule():
    assert duid_from_mac(UNIT_MAC) == "00005E005301"
    assert duid_from_mac("aa-bb-cc-dd-ee-ff") == "AABBCCDDEEFF"


def test_every_command_renders_to_its_example(spec):
    duid = duid_from_mac(UNIT_MAC)
    commands = spec["commands"]
    assert set(INVENTED) == set(commands), "INVENTED must cover every command"
    for name, command in commands.items():
        values = {"duid": duid, **INVENTED[name]}
        line = render(command["body"], values)
        assert line == command["example_body"], name
        assert frame(line).endswith(b"\r\n")
        # Every request is one well-formed XML element of type Request.
        root = ET.fromstring(line)
        assert root.tag == "Request", name


def test_holes_are_declared_parameters(spec):
    for name, command in spec["commands"].items():
        holes = set(HOLE.findall(command["body"]))
        declared = set(command.get("parameters") or {})
        assert holes == declared, f"{name}: holes {holes} vs parameters {declared}"


def test_enum_parameters_match_the_attribute_table(spec, dplug):
    attrs = dplug["attributes"]
    pairs = {
        "set_hvac_mode": ("mode", "AC_FUN_OPMODE"),
        "set_fan_mode": ("fan", "AC_FUN_WINDLEVEL"),
        "set_preset": ("preset", "AC_FUN_COMODE"),
    }
    for command, (param, attr) in pairs.items():
        enum = spec["commands"][command]["parameters"][param]["enum"]
        assert enum == attrs[attr]["values"], command
    swing = spec["commands"]["set_swing"]["parameters"]["direction"]["enum"]
    assert set(swing) <= set(attrs["AC_FUN_DIRECTION"]["values"])
    ranges = attrs["AC_FUN_TEMPSET"]["range_by_unit"]
    assert ranges == {"C": [16, 30], "F": [60, 86]}
    temp = spec["commands"]["set_temperature"]["parameters"]["temperature"]
    # The range depends on the unit, so the parameter carries no fixed one,
    # and its unit follows the FAHRENHEIT option bit like the readings do.
    assert "min" not in temp and "max" not in temp
    assert temp["unit_source"] == "device_setting"
    assert set(temp["unit_values"].values()) == set(ranges)
    fields = {f["name"]: f for f in spec["payload_formats"]["DeviceStateResponse"]["fields"]}
    for name in ("AC_FUN_TEMPSET", "AC_FUN_TEMPNOW"):
        assert fields[name]["unit_reference"] == temp["unit_reference"], name
        assert fields[name]["unit_values"] == temp["unit_values"], name
    assert temp["unit_reference"].split(".")[1] in fields
    fahrenheit_bit = next(int(k) for k, v in attrs_option_bits(spec).items() if v.startswith("FAHRENHEIT"))
    assert {k for k, v in temp["unit_values"].items() if v == "F"} == {fahrenheit_bit}


def test_control_requests_name_the_attribute_they_set(spec):
    expected = {
        "turn_on": ("AC_FUN_POWER", "On"),
        "turn_off": ("AC_FUN_POWER", "Off"),
        "set_hvac_mode": ("AC_FUN_OPMODE", "Cool"),
        "set_temperature": ("AC_FUN_TEMPSET", "24"),
        "set_fan_mode": ("AC_FUN_WINDLEVEL", "Mid"),
        "set_swing": ("AC_FUN_DIRECTION", "SwingUD"),
        "set_preset": ("AC_FUN_COMODE", "Quiet"),
    }
    for name, (attr_id, value) in expected.items():
        root = ET.fromstring(spec["commands"][name]["example_body"])
        assert root.get("Type") == "DeviceControl"
        control = root.find("Control")
        assert control.get("DUID") == "00005E005301"
        attr = control.find("Attr")
        assert (attr.get("ID"), attr.get("Value")) == (attr_id, value), name


def test_xml_escaping_in_attribute_holes(spec):
    body = spec["commands"]["provision_wifi"]["body"]
    line = render(body, {"ssid": 'A&B "net"', "password": "<pw>"})
    cfg = ET.fromstring(line).find("ConnectionConfig")
    assert cfg.get("SSID") == 'A&B "net"'
    assert cfg.get("Key1") == "<pw>"


def test_device_state_example_decodes(spec, dplug):
    fmt = spec["payload_formats"]["DeviceStateResponse"]
    root = parse_line(fmt["example"])
    assert root.tag == "Response"
    assert (root.get("Type"), root.get("Status")) == ("DeviceState", "Okay")
    device = root.find("DeviceState/Device")
    assert device.get("DUID") == duid_from_mac(UNIT_MAC)
    state = {a.get("ID"): a.get("Value") for a in device.iter("Attr")}
    attrs = dplug["attributes"]
    for key in ("AC_FUN_POWER", "AC_FUN_OPMODE", "AC_FUN_WINDLEVEL",
                "AC_FUN_DIRECTION", "AC_FUN_COMODE"):
        assert state[key] in attrs[key]["values"], key
    low, high = attrs["AC_FUN_TEMPSET"]["range_by_unit"]["C"]
    assert low <= int(state["AC_FUN_TEMPSET"]) <= high
    assert int(state["AC_FUN_TEMPNOW"]) == 27
    # The read_state returns list names exactly what the climate entity reads.
    returns = {r["name"] for r in spec["commands"]["read_state"]["returns"]}
    climate = next(e for e in spec["entities"] if e["platform"] == "climate")
    assert set(climate["state_mapping"].values()) <= returns
    assert set(climate["state_mapping"].values()) <= set(state)


def test_prologue_is_tolerated_on_unit_lines():
    root = parse_line('<?xml version="1.0" encoding="utf-8" ?><Update Type="InvalidateAccount"/>')
    assert (root.tag, root.get("Type")) == ("Update", "InvalidateAccount")


def test_status_push_and_token_and_auth_examples(spec):
    formats = spec["payload_formats"]
    push = parse_line(formats["StatusUpdate"]["example"])
    assert (push.tag, push.get("Type")) == ("Update", "Status")
    assert {a.get("ID"): a.get("Value") for a in push.iter("Attr")} == {"AC_FUN_TEMPNOW": "26"}

    token = parse_line(formats["TokenUpdate"]["example"])
    assert (token.get("Type"), token.get("Status")) == ("GetToken", "Completed")
    assert token.get("Token") == TOKEN
    # The 2014 client's extraction rule (first Token="..." on the line) agrees.
    assert re.search(r'Token="([^"]*)"', formats["TokenUpdate"]["example"]).group(1) == TOKEN

    auth = parse_line(formats["AuthTokenResponse"]["example"])
    assert (auth.get("Type"), auth.get("Status")) == ("AuthToken", "Okay")
    assert re.fullmatch(r"\d{4}-\d{2}-\d{2}/\d{2}:\d{2}:\d{2}", auth.get("StartFrom"))


def test_greeting_selects_the_variant(spec):
    assert classify_greeting("DPLUG-1.6") == "A"
    assert classify_greeting("DRC-1.00\r\n") == "A0"
    assert classify_greeting("HTTP/1.1 400 Bad Request") is None
    prefixes = {v["model"]: v["identification"]["model_prefix"] for v in spec["device"]["variants"]}
    assert classify_greeting(prefixes["DPLUG 2878 (AC14K, 2013-2015)"] + ".6") == "A"
    assert classify_greeting(prefixes["DRC 2878 (2011-2012)"]) == "A0"


def test_option_code_worked_example(dplug):
    bits = dplug["option_code"]["bits"]
    masks = sorted(int(m) for m in bits)
    assert masks == [1 << n for n in range(16)]
    found = option_features(32936, bits)
    assert found == {"INV_TYPE", "COLOR_OF_WIND", "LOW_SOUND", "TURBO_HEATMODE"}
    # COOL_ONLY is inverted: heat is available because the bit is clear.
    assert "COOL_ONLY" not in found
    assert "LR_LOUVER" not in found


def test_rest_8888_bodies_use_declared_values(spec):
    rest = spec["protocol_details"]["samsung_rest_8888"]["requests"]
    for name, request in rest.items():
        if "body" not in request:
            continue
        body = json.loads(request["body"])
        for key, allowed in (request.get("values") or {}).items():
            inner = body.get(key)
            if inner is None:  # nested, e.g. Operation.power
                inner = next(v[key] for v in body.values() if isinstance(v, dict) and key in v)
            if isinstance(allowed, dict):
                allowed = [int(k) for k in allowed]
            items = inner if isinstance(inner, list) else [inner]
            for item in items:
                assert item in allowed, f"{name}: {item!r} not in {allowed}"
    assert json.loads(rest["set_temperature"]["body"]) == {"desired": 24}


def test_no_key_material_or_private_addresses_leak():
    for path in (SPEC_PATH, DOC_PATH):
        text = path.read_text(encoding="utf-8")
        assert "BEGIN CERTIFICATE" not in text and "PRIVATE KEY-----" not in text
        for address in re.findall(r"192\.168\.\d+\.\d+", text):
            assert address in {"192.168.1.50", "192.168.1.254"}, (path.name, address)
    assert "192.168.1.254" not in DOC_PATH.read_text(encoding="utf-8")


def attrs_option_bits(spec) -> dict:
    return spec["protocol_details"]["samsung_dplug"]["option_code"]["bits"]


def test_udp_discovery_sends_fixed_bytes_and_keeps_only_replies_with_a_mac(spec):
    method = spec["device"]["discovery"]["methods"][0]["udp_broadcast"]
    assert "probe_template" not in method
    probe = bytes.fromhex(method["probe_hex"]).decode("ascii")
    lines = probe.split("\r\n")
    assert lines[0] == "NOTIFY * HTTP/1.1"
    assert "MESSAGE_TYPE: CONTROLLER_START" in lines
    assert "SPEC_VER: MSpec-1.00" in lines
    assert probe.endswith("\r\n\r\n")
    (condition,) = method["response_match"]
    assert condition["source"] == "header:MAC_ADDR"
    pattern = re.compile(condition["value"])
    assert pattern.search(UNIT_MAC.replace(":", ""))
    assert pattern.search(UNIT_MAC)
    assert not pattern.search("uuid:2f402f80-da50-11e1-9b23-0017880a1b2c")
