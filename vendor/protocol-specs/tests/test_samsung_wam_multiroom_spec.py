# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the Samsung WAM spec's port-55001 surface renders from the spec alone.

`device-specs/devices/samsung-wam-multiroom.yaml` binds every control to a
percent-encoded XML fragment carried in an HTTP GET query string. This module
transcribes what the spec's `protocol_details.uic_api` says about that
envelope, using nothing but the standard library, and holds every command to
it: each path must decode to a well-formed fragment of the documented shape,
re-encode to itself, and render its published worked example. It also
transcribes the event-stream framing (status-line split plus Content-Length)
and the response parse rule and runs them on the spec's own examples, the way
`test_wemo_spec.py` holds the Wemo surface honest.
"""

from __future__ import annotations

import ipaddress
import re
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "samsung-wam-multiroom.yaml"
DOC_PATH = REPO_ROOT / "docs" / "devices" / "samsung-wam-multiroom.md"

PLACEHOLDER = re.compile(r"\{([a-z_]+)\}")
STATUS_LINE = re.compile(rb"HTTP/1\.1 (\d{3})[^\r\n]*\r\n")
CONTENT_LENGTH = re.compile(rb"^Content-Length: (\d+)", re.MULTILINE | re.IGNORECASE)


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def http_commands(spec) -> dict:
    return {n: c for n, c in spec["commands"].items() if c.get("transport") == "http"}


# --------------------------------------------------------------------------
# Transcriptions of protocol_details.uic_api
# --------------------------------------------------------------------------


def encode(api: str, fragment: str) -> str:
    """request_format.description: urllib.parse.quote defaults ('/' kept)."""
    return f"/{api}?cmd={urllib.parse.quote(fragment)}"


def decode(path: str) -> tuple[str, str]:
    """Split a command path into (API, XML fragment)."""
    api, _, query = path.lstrip("/").partition("?")
    key, _, value = query.partition("=")
    assert key == "cmd"
    return api, urllib.parse.unquote(value)


def fill(template: str, values: dict) -> str:
    return PLACEHOLDER.sub(lambda m: str(values[m.group(1)]), template)


def parse_fragment(fragment: str) -> dict:
    """request_format.fragment: optional pwron, a name, then <p> arguments."""
    root = ET.fromstring(f"<cmd>{fragment}</cmd>")
    children = list(root)
    pwron = children[0].tag == "pwron"
    if pwron:
        assert children[0].text == "on"
        children = children[1:]
    assert children[0].tag == "name"
    args = []
    for p in children[1:]:
        assert p.tag == "p"
        kind = p.get("type")
        assert kind in {"dec", "str", "cdata", "dec_arr"}
        if kind == "cdata":
            assert p.get("val") == "empty"
            args.append((p.get("name"), kind, p.text))
        else:
            args.append((p.get("name"), kind, p.get("val")))
    return {"pwron": pwron, "name": children[0].text, "args": args}


def parse_response(body: str) -> dict:
    """response_format.parse_rule."""
    root = ET.fromstring(body)
    response = root.find("response")
    return {
        "api": root.tag,
        "method": root.findtext("method"),
        "user": root.findtext("user_identifier"),
        "success": response.get("result") == "ok",
        "data": {child.tag: (child.text or "").strip() for child in response},
    }


def split_stream(data: bytes) -> list[str]:
    """event_stream.framing: split on the status line, trust Content-Length,
    drop non-200 responses."""
    bodies = []
    starts = [m.start() for m in STATUS_LINE.finditer(data)]
    for start in starts:
        status = int(STATUS_LINE.match(data, start).group(1))
        head, _, rest = data[start:].partition(b"\r\n\r\n")
        length = int(CONTENT_LENGTH.search(head).group(1))
        if status == 200 and len(rest) >= length:
            bodies.append(rest[:length].decode("utf-8"))
    return bodies


def http_response(body: str, status: str = "200 OK") -> bytes:
    raw = body.encode("utf-8")
    return (
        f"HTTP/1.1 {status}\r\nContent-Type: text/html\r\n"
        f"Content-Length: {len(raw)}\r\n\r\n"
    ).encode("ascii") + raw


# --------------------------------------------------------------------------
# Spec-level facts
# --------------------------------------------------------------------------


def test_spec_is_an_untested_http_spec_on_port_55001(spec):
    device = spec["device"]
    assert device["testing"]["status"] == "untested"
    assert device["transport"] == "http"
    assert device["identification"]["default_port"] == 55001
    assert spec["protocol_details"]["uic_api"]["port"] == 55001


def test_every_http_command_targets_uic_or_cpm_with_get(http_commands):
    assert len(http_commands) >= 20
    for name, command in http_commands.items():
        assert command["method"] == "GET", name
        api, _ = decode(command["path"])
        assert api in {"UIC", "CPM"}, name


# --------------------------------------------------------------------------
# Every command path is a well-formed, canonically encoded fragment
# --------------------------------------------------------------------------


def _sample(param: dict):
    if "enum" in param:
        return param["enum"][0]
    if param.get("type") == "integer":
        return param.get("min", 0)
    return "x"


def test_every_path_decodes_to_the_documented_fragment_shape(http_commands):
    for name, command in http_commands.items():
        params = command.get("parameters") or {}
        assert set(PLACEHOLDER.findall(command["path"])) == set(params), name
        path = fill(command["path"], {k: _sample(v) for k, v in params.items()})
        api, fragment = decode(path)
        parsed = parse_fragment(fragment)
        assert parsed["name"][0].isupper(), name
        # Setters wake the unit; reads never carry the prefix.
        if parsed["name"].startswith(("Get", "SetUngroup")):
            assert not parsed["pwron"], name
        # Canonical: re-encoding the decoded fragment reproduces the path.
        assert encode(api, fragment) == path, f"{name}: path is not quote()-encoded"


@pytest.mark.parametrize(
    "name, values, expected",
    [
        ("set_volume", {"volume": 12},
         ("SetVolume", True, [("volume", "dec", "12")])),
        ("mute_on", {}, ("SetMute", True, [("mute", "str", "on")])),
        ("mute_off", {}, ("SetMute", True, [("mute", "str", "off")])),
        ("set_func", {"function": "bt"},
         ("SetFunc", True, [("function", "str", "bt")])),
        ("play", {}, ("SetPlaybackControl", True,
                      [("playbackcontrol", "str", "resume")])),
        ("cp_play", {}, ("SetPlaybackControl", True,
                         [("playbackcontrol", "str", "play")])),
        ("next_track", {}, ("SetTrickMode", True, [("trickmode", "str", "next")])),
        ("get_main_info", {}, ("GetMainInfo", False, [])),
    ],
)
def test_command_renders_the_known_invocation(http_commands, name, values, expected):
    api, fragment = decode(fill(http_commands[name]["path"], values))
    parsed = parse_fragment(fragment)
    assert (parsed["name"], parsed["pwron"], parsed["args"]) == expected


def test_uic_and_cpm_playback_are_distinct_commands(http_commands):
    assert decode(http_commands["play"]["path"])[0] == "UIC"
    for name in ("cp_play", "cp_pause", "cp_stop", "get_device_id", "get_radio_info"):
        assert decode(http_commands[name]["path"])[0] == "CPM", name


def test_example_bodies_are_what_the_commands_render(http_commands):
    values = {"set_volume": {"volume": 12}, "set_func": {"function": "bt"}}
    checked = 0
    for name, command in http_commands.items():
        example = command.get("example_body")
        if example is None:
            continue
        rendered = f"GET {fill(command['path'], values[name])} HTTP/1.1"
        assert rendered == example, name
        checked += 1
    assert checked >= 2


def test_worked_example_round_trips(spec, http_commands):
    worked = spec["protocol_details"]["uic_api"]["request_format"]["worked_example"]
    assert f"GET {encode('UIC', worked['xml'])} HTTP/1.1" == worked["request_line"]
    assert worked["request_line"] == http_commands["set_volume"]["example_body"]


def test_argument_type_forms_parse(spec):
    forms = spec["protocol_details"]["uic_api"]["request_format"]["argument_types"]
    for kind, form in forms.items():
        p = ET.fromstring(form)
        assert p.tag == "p" and p.get("type") == kind


# --------------------------------------------------------------------------
# Responses and the event stream
# --------------------------------------------------------------------------


def test_success_example_parses(spec):
    endpoint = next(e for e in spec["http_endpoints"] if e["path"] == "/UIC")
    parsed = parse_response(endpoint["response_body"]["example"])
    assert parsed == {
        "api": "UIC",
        "method": "VolumeLevel",
        "user": "public",
        "success": True,
        "data": {"volume": "12"},
    }
    # The reply name differs from the request name; the spec says which.
    table = spec["protocol_details"]["uic_api"]["response_format"]["request_to_reply"]
    assert table["GetVolume"] == table["SetVolume"] == parsed["method"]


def test_error_example_parses_as_ng(spec):
    body = spec["protocol_details"]["uic_api"]["response_format"]["error_example"]
    parsed = parse_response(body)
    assert parsed["success"] is False
    assert parsed["data"]["errCode"] == "Wifi Sub Mode is CP"


def test_event_stream_split_recovers_back_to_back_responses(spec):
    endpoint = next(e for e in spec["http_endpoints"] if e["path"] == "/UIC")
    first = endpoint["response_body"]["example"]
    second = spec["protocol_details"]["uic_api"]["response_format"]["error_example"]
    stream = (
        http_response(first)
        + http_response("<x/>", "404 Not Found")
        + http_response(second)
    )
    bodies = split_stream(stream)
    assert bodies == [first, second]
    assert [parse_response(b)["method"] for b in bodies] == ["VolumeLevel", "MusicInfo"]


# --------------------------------------------------------------------------
# Grouping template
# --------------------------------------------------------------------------


def test_grouping_template_renders_the_worked_example(spec):
    grouping = spec["protocol_details"]["grouping"]
    values = grouping["worked_example"]["values"]
    members = fill(grouping["member_template"], values)
    rendered = fill(grouping["master_template"].replace("{members}", members), values)
    assert rendered == grouping["worked_example"]["xml"]
    parsed = parse_fragment(rendered)
    assert parsed["name"] == "SetMultispkGroup"
    args = {name: val for name, _, val in parsed["args"]}
    assert args["type"] == "main"
    assert int(args["spknum"]) == 1 + sum(1 for n, _, _ in parsed["args"] if n == "subspkip")
    for name, _, val in parsed["args"]:
        if name.endswith("macaddr"):
            assert re.fullmatch(r"([0-9a-f]{2}:){5}[0-9a-f]{2}", val), "MACs are colon-separated"


def test_grouping_sub_template_parses(spec):
    grouping = spec["protocol_details"]["grouping"]
    values = dict(grouping["worked_example"]["values"], master_ip="192.168.1.50")
    parsed = parse_fragment(fill(grouping["sub_template"], values))
    assert dict((n, v) for n, _, v in parsed["args"])["type"] == "sub"


# --------------------------------------------------------------------------
# Clean-room hygiene
# --------------------------------------------------------------------------


def _ipv4s(text: str) -> set[str]:
    return set(re.findall(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", text))


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH])
def test_only_placeholder_lan_addresses(path):
    text = path.read_text(encoding="utf-8")
    for ip in _ipv4s(text):
        addr = ipaddress.ip_address(ip)
        if ip in {"0.0.0.0", "239.255.255.250"}:
            continue
        assert addr in ipaddress.ip_network("192.168.1.48/28") and 50 <= int(ip.split(".")[-1]) <= 59, ip


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH])
def test_only_placeholder_macs(path):
    text = path.read_text(encoding="utf-8").lower()
    for mac in re.findall(r"\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b", text):
        assert mac.startswith("00:00:5e:00:53:") or mac in {
            "aa:bb:cc:dd:ee:ff",
            "00:00:00:00:00:00",
        }, mac
