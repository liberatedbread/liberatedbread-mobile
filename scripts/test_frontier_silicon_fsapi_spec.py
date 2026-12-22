# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the Frontier Silicon FSAPI spec can be driven from the spec alone.

`device-specs/devices/frontier-silicon-fsapi.yaml` describes the NetRemote
HTTP API that every Frontier-module internet radio serves. This module
transcribes what the YAML says -- the request grammar, the response XML, the
LIST_GET_NEXT paging rule, the play-caps bitmask and the node enums -- using
nothing but the standard library, and holds the spec to its own examples, the
way `test_wemo_spec.py` holds the Wemo surface honest. It imports none of our
code and no FSAPI client.
"""

from __future__ import annotations

import ipaddress
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "frontier-silicon-fsapi.yaml"
DOC_PATH = REPO_ROOT / "docs" / "devices" / "frontier-silicon-fsapi.md"

PLACEHOLDER = re.compile(r"\{([a-z_]+)\}")


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def details(spec) -> dict:
    return spec["protocol_details"]


@pytest.fixture(scope="module")
def nodes(details) -> dict:
    return {entry["node"]: entry for entry in details["nodes"]}


# --------------------------------------------------------------------------
# Transcriptions of the spec
# --------------------------------------------------------------------------


def render(path: str, values: dict) -> str:
    """Fill `{name}` placeholders; refuse to send a path with a blank left."""
    out = path
    for name, value in values.items():
        out = out.replace("{" + name + "}", str(value))
    missing = PLACEHOLDER.findall(out)
    assert not missing, f"unfilled placeholders {missing} in {path}"
    return out


def with_base(path: str, webfsapi: str) -> str:
    """initialization: paths are written against /fsapi; swap in the base
    the radio's /device document names."""
    assert path.startswith("/fsapi/")
    return webfsapi.rstrip("/") + path[len("/fsapi"):]


def parse_response(xml_text: str) -> tuple[str, str | None]:
    """response_format: root fsapiResponse, a <status>, and for a GET a
    <value> wrapping one typed element. Returns (status, text-or-None)."""
    root = ET.fromstring(xml_text)
    assert root.tag == "fsapiResponse"
    status = root.findtext("status")
    value = root.find("value")
    if value is None or len(value) == 0:
        return status, None
    return status, (value[0].text or "")


def resolve(xml_text: str, dotted: str) -> str | None:
    """Entity state paths: dotted element names from the response root."""
    node = ET.fromstring(xml_text)
    for part in dotted.split("."):
        node = node.find(part)
        if node is None:
            return None
    return node.text


def parse_list(xml_text: str) -> tuple[list[tuple[int, dict]], bool]:
    """LIST_GET_NEXT: <item key=K> with <field name=F><TYPE>V</TYPE></field>
    children, then <listend/> after the final item."""
    root = ET.fromstring(xml_text)
    items = []
    for item in root.findall("item"):
        fields = {}
        for field in item.findall("field"):
            typed = field[0]
            text = typed.text or ""
            numeric = typed.tag in {"u8", "u16", "u32", "s8", "s16", "s32"}
            fields[field.attrib["name"]] = int(text) if numeric else text
        items.append((int(item.attrib["key"]), fields))
    return items, root.find("listend") is not None


def decode_caps(value: int, bits: dict) -> set[str]:
    return {name for bit, name in bits.items() if value & (1 << int(bit))}


# --------------------------------------------------------------------------
# The request grammar
# --------------------------------------------------------------------------


def test_every_command_is_a_get_with_the_pin(spec):
    for name, command in spec["commands"].items():
        assert command["transport"] == "http", name
        assert command["method"] == "GET", f"{name}: FSAPI never POSTs"
        if name == "get_device_description":
            assert command["path"] == "/device"
            continue
        assert "pin={pin}" in command["path"], name
        assert command["parameters"]["pin"]["source"] == "credential:pin", name


def test_every_placeholder_is_a_declared_parameter(spec):
    for name, command in spec["commands"].items():
        declared = set((command.get("parameters") or {}))
        used = set(PLACEHOLDER.findall(command["path"]))
        assert used <= declared, f"{name}: {used - declared} undeclared"


def test_set_commands_carry_a_value_and_gets_do_not(spec):
    for name, command in spec["commands"].items():
        path = command["path"]
        if "/SET/" in path:
            assert "&value=" in path, name
        if "/GET/" in path:
            assert "value=" not in path, name


def test_a_set_volume_renders_to_the_documented_url(spec):
    url = render(spec["commands"]["set_volume"]["path"], {"pin": "1234", "level": 12})
    full = with_base(url, "http://192.168.1.50:2244/fsapi")
    parts = urlsplit(full)
    assert parts.port == 2244
    assert parts.path == "/fsapi/SET/netRemote.sys.audio.volume"
    assert parse_qs(parts.query) == {"pin": ["1234"], "value": ["12"]}


def test_list_paths_start_before_the_first_key(spec):
    for name in ("list_valid_modes", "list_presets"):
        path = spec["commands"][name]["path"]
        assert re.search(r"/LIST_GET_NEXT/netRemote\.[A-Za-z.]+/-1\?", path), name
        assert "maxItems=" in path, name


def test_the_default_pin_is_the_product_wide_one(spec):
    pin = spec["device"]["pairing"]["pin"]
    assert pin == {**pin, "source": "fixed_default", "value": "1234", "length": 4}


def test_ssdp_target_is_the_fsapi_one(spec):
    targets = spec["device"]["identification"]["ssdp_search_targets"]
    assert targets == ["urn:schemas-frontier-silicon-com:undok:fsapi:1"]


# --------------------------------------------------------------------------
# Responses, held to the spec's own examples
# --------------------------------------------------------------------------


def test_get_example_parses(details):
    status, value = parse_response(details["response_format"]["examples"]["get"])
    assert (status, value) == ("FS_OK", "4")


def test_set_example_carries_only_a_status(details):
    status, value = parse_response(details["response_format"]["examples"]["set"])
    assert (status, value) == ("FS_OK", None)


def test_error_status_is_a_documented_code(details):
    fmt = details["response_format"]
    status, _ = parse_response(fmt["examples"]["error"])
    assert status in fmt["status_codes"]


def test_create_session_yields_a_decimal_id(details):
    root = ET.fromstring(details["response_format"]["examples"]["create_session"])
    assert root.findtext("status") == "FS_OK"
    assert root.findtext("sessionId").isdigit()


def test_device_document_names_the_api_base(details):
    root = ET.fromstring(details["response_format"]["examples"]["device"])
    base = root.find("webfsapi").text
    assert urlsplit(base).path == "/fsapi"
    assert root.findtext("friendlyName")


def test_list_example_pages_and_ends(details):
    items, ended = parse_list(details["response_format"]["examples"]["list"])
    assert ended
    assert [key for key, _ in items] == [0, 1]
    assert items[1][1]["id"] == "DAB"
    assert items[0][1]["selectable"] == 1


def test_every_value_tag_in_the_nodes_is_documented(details):
    tags = set(details["response_format"]["value_tags"])
    for entry in details["nodes"]:
        if entry["type"] != "list":
            assert entry["type"] in tags, entry["node"]


def test_entity_state_paths_resolve_against_a_get(spec, details):
    example = details["response_format"]["examples"]["get"]
    for entity in spec["entities"]:
        mapping = entity.get("state_mapping") or {}
        path = mapping.get("value") or mapping.get("is_on")
        if path == "value.u8":
            assert resolve(example, path) == "4", entity["name"]
        elif path is not None:
            assert path.startswith("value."), entity["name"]


# --------------------------------------------------------------------------
# Enums: commands, entities and the node table agree
# --------------------------------------------------------------------------


def _set_value(path: str) -> int:
    return int(parse_qs(urlsplit(path).query)["value"][0])


def test_play_control_commands_match_the_node_enum(spec, nodes):
    enum = nodes["netRemote.play.control"]["values"]
    by_name = {v: int(k) for k, v in enum.items()}
    expected = {"stop": "stop", "play": "play", "pause": "pause",
                "next_track": "next", "previous_track": "previous"}
    for command, label in expected.items():
        assert _set_value(spec["commands"][command]["path"]) == by_name[label], command


def test_power_and_mute_commands_match_the_node_enums(spec, nodes):
    power = nodes["netRemote.sys.power"]["values"]
    mute = nodes["netRemote.sys.audio.mute"]["values"]
    assert power[_set_value(spec["commands"]["power_on"]["path"])] == "on"
    assert power[_set_value(spec["commands"]["power_off"]["path"])] == "standby"
    assert mute[_set_value(spec["commands"]["mute_on"]["path"])] == "muted"
    assert mute[_set_value(spec["commands"]["mute_off"]["path"])] == "unmuted"


def test_player_status_sensor_matches_the_node_enum(spec, nodes):
    enum = nodes["netRemote.play.status"]["values"]
    sensor = next(e for e in spec["entities"] if e["name"] == "Player status")
    table = {k: v for k, v in sensor["state_mapping"].items() if isinstance(k, int)}
    assert table == enum


def test_no_mode_sentinel_is_all_ones(nodes):
    assert nodes["netRemote.sys.mode"]["special"] == {0xFFFFFFFF: "no mode / unknown"}


def test_play_caps_vector_from_the_write_up(nodes):
    """The write-up shows an internet-radio station reporting 2060; with the
    spec's bit table that is skip next, skip previous and add preset -- the
    three things a live stream can do."""
    bits = nodes["netRemote.play.caps"]["bits"]
    assert decode_caps(2060, bits) == {"skip_next", "skip_previous", "add_preset"}
    assert decode_caps(0, bits) == set()
    assert len(set(bits.values())) == len(bits)


def test_volume_ceiling_is_steps_minus_one(spec):
    """volumeSteps counts zero; a radio answering 33 accepts 0..32, which is
    the static ceiling the entity and command declare."""
    steps = 33
    assert spec["commands"]["set_volume"]["parameters"]["level"]["max"] == steps - 1
    volume = next(e for e in spec["entities"] if e["name"] == "Volume")
    assert (volume["min"], volume["max"]) == (0, steps - 1)


def test_rssi_conversion_endpoints():
    """nodes: dBm = value * 0.6 - 80 (afsapi's linear scale)."""
    def dbm(pct: int) -> int:
        return int(round(pct * 0.6 - 80))
    assert (dbm(0), dbm(100), dbm(50)) == (-80, -20, -50)


# --------------------------------------------------------------------------
# Honesty and clean-room
# --------------------------------------------------------------------------


def test_nothing_claims_confirmation(spec):
    assert spec["device"]["testing"]["status"] == "untested"
    for name, command in spec["commands"].items():
        assert command["verification"] != "confirmed", name


def test_advanced_commands_explain_themselves(spec):
    for name, command in spec["commands"].items():
        if command.get("advanced"):
            assert command.get("advanced_reason"), name
    assert spec["commands"]["set_pin"]["advanced"] is True


def _private_ips(text: str):
    for match in re.findall(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", text):
        try:
            address = ipaddress.ip_address(match)
        except ValueError:
            continue
        if address.is_private:
            yield address


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH], ids=["spec", "doc"])
def test_lan_addresses_are_placeholders(path):
    allowed = {ipaddress.ip_address(f"192.168.1.{n}") for n in range(50, 60)}
    for address in _private_ips(path.read_text(encoding="utf-8")):
        assert address in allowed, f"{path.name}: {address} is not a placeholder"


def test_doc_page_exists_and_points_at_the_spec():
    text = DOC_PATH.read_text(encoding="utf-8")
    assert "frontier-silicon-fsapi.yaml" in text
    assert "1234" in text
