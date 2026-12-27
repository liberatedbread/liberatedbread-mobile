# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the AURALiC Lightning spec's SOAP surface renders from the spec alone.

`device-specs/devices/auralic-lightning-streamer.yaml` binds its buttons to
OpenHome and UPnP AV SOAP actions through `soap_common`. This module
transcribes what the YAML says -- the envelope template, the SOAPACTION
format, the SSDP M-SEARCH and the response parse rule -- using nothing but the
standard library, and holds the spec to its own published examples, the way
`test_wemo_spec.py` holds the Wemo surface honest.

It also pins the two things this spec is most likely to drift on: a
command's `verification` may never be stronger than what the spec says about
the service it calls, and the dated shutdown timeline must keep its sources.
"""

from __future__ import annotations

import ipaddress
import re
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "auralic-lightning-streamer.yaml"
DOC_PATH = REPO_ROOT / "docs" / "devices" / "auralic-lightning-streamer.md"

SOAP_ENV = "http://schemas.xmlsoap.org/soap/envelope/"
STRENGTH = {"hypothesis": 0, "reported": 1, "confirmed": 2}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def soap_commands(spec) -> dict:
    return {
        name: command
        for name, command in spec["commands"].items()
        if command.get("transport") == "soap"
    }


# --------------------------------------------------------------------------
# Transcriptions of the spec (soap_common, protocol_details.ssdp)
# --------------------------------------------------------------------------


def xml_escape(value: str) -> str:
    """soap_common.request_format.escaping: XML-escape argument values."""
    return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def render_envelope(template: str, service: str, action: str, arguments: dict) -> str:
    """soap_common.request_format.template, filled as its description says:
    arguments are unqualified children, one per line, in declared order."""
    body = "\n".join(f"<{k}>{xml_escape(str(v))}</{k}>" for k, v in arguments.items())
    return (
        template.replace("{action}", action)
        .replace("{serviceType}", service)
        .replace("{arguments}", body)
    )


def fill(arguments: dict, values: dict) -> dict:
    """Substitute `{param}` placeholders from `values`."""
    out = {}
    for key, raw in (arguments or {}).items():
        text = str(raw)
        for name, value in values.items():
            text = text.replace("{" + name + "}", str(value))
        out[key] = text
    return out


def soapaction(fmt: str, service: str, action: str) -> str:
    """soap_common.soapaction_format."""
    return fmt.replace("<serviceType>", service).replace("<Action>", action)


def parse_response(xml_text: str) -> dict:
    """soap_common.response_format.parse_rule:
    envelope -> Body -> first child -> {child.tag: child.text}."""
    root = ET.fromstring(xml_text)
    body = root.find(f"{{{SOAP_ENV}}}Body")
    first = list(body)[0]
    return {child.tag: child.text for child in first}


def m_search(st: str, mx: int = 2) -> bytes:
    """Standard UPnP 1.0 M-SEARCH, as protocol_details.ssdp.notes describes."""
    lines = [
        "M-SEARCH * HTTP/1.1",
        "HOST: 239.255.255.250:1900",
        'MAN: "ssdp:discover"',
        f"MX: {mx}",
        f"ST: {st}",
        "",
        "",
    ]
    return "\r\n".join(lines).encode("ascii")


# --------------------------------------------------------------------------
# Rendering
# --------------------------------------------------------------------------


def test_spec_is_a_shutdown_untested_soap_spec(spec):
    device = spec["device"]
    assert device["manufacturer_status"] == "shutdown"
    assert device["testing"]["status"] == "untested"
    assert device["transport"] == "soap"


def test_soap_common_example_is_what_the_template_renders(spec):
    common = spec["soap_common"]["request_format"]
    rendered = render_envelope(
        common["template"],
        "urn:av-openhome-org:service:Product:1",
        "SetStandby",
        {"Value": "false"},
    )
    assert rendered == common["example"]["body"]


def test_every_example_body_is_what_its_command_renders(spec, soap_commands):
    template = spec["soap_common"]["request_format"]["template"]
    # Parameter values the published examples were written with.
    example_values = {"rc_set_volume": {"volume": 30}}
    checked = 0
    for name, command in soap_commands.items():
        example = command.get("example_body")
        if example is None:
            continue
        args = fill(command.get("arguments"), example_values.get(name, {}))
        rendered = render_envelope(template, command["service"], command["action"], args)
        assert rendered == example, f"{name}: example_body drifted from the template"
        checked += 1
    assert checked >= 3


@pytest.mark.parametrize(
    "name, values, expected",
    [
        ("standby_off", {}, {"Value": "false"}),
        ("standby_on", {}, {"Value": "true"}),
        ("set_source_index", {"index": 2}, {"Value": "2"}),
        ("playlist_seek_id", {"id": 7}, {"Value": "7"}),
        (
            "playlist_insert",
            {
                "after_id": 0,
                "uri": "http://192.168.1.50:8080/track.flac",
                "metadata": '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"/>',
            },
            {
                "AfterId": "0",
                "Uri": "http://192.168.1.50:8080/track.flac",
                "Metadata": '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"/>',
            },
        ),
        (
            "rc_set_volume",
            {"volume": 30},
            {"InstanceID": "0", "Channel": "Master", "DesiredVolume": "30"},
        ),
        ("avt_play", {}, {"InstanceID": "0", "Speed": "1"}),
    ],
)
def test_rendered_envelopes_parse_to_the_intended_call(spec, name, values, expected):
    command = spec["commands"][name]
    template = spec["soap_common"]["request_format"]["template"]
    rendered = render_envelope(
        template, command["service"], command["action"], fill(command["arguments"], values)
    )
    root = ET.fromstring(rendered)
    body = root.find(f"{{{SOAP_ENV}}}Body")
    (action,) = list(body)
    # The action element is namespaced to the service type...
    assert action.tag == f"{{{command['service']}}}{command['action']}"
    # ...and its arguments are unqualified, in declared order, with escaped
    # DIDL-Lite arriving back as text, never as child elements.
    assert [child.tag for child in action] == list(expected)
    assert {child.tag: child.text for child in action} == expected


def test_every_template_placeholder_is_a_declared_parameter(soap_commands):
    for name, command in soap_commands.items():
        declared = set(command.get("parameters") or {})
        used = set()
        for value in (command.get("arguments") or {}).values():
            used |= set(re.findall(r"\{([a-z_]+)\}", str(value)))
        assert used == declared, f"{name}: placeholders {used} vs parameters {declared}"


def test_soapaction_header_has_literal_quotes(spec):
    fmt = spec["soap_common"]["soapaction_format"]
    header = soapaction(fmt, "urn:av-openhome-org:service:Playlist:1", "Play")
    assert header == '"urn:av-openhome-org:service:Playlist:1#Play"'


def test_response_example_parses_by_the_rule(spec):
    example = spec["soap_common"]["response_format"]["example"]
    assert parse_response(example) == {"Value": "Playing"}


def test_m_search_example_is_a_valid_request(spec):
    ssdp = spec["protocol_details"]["ssdp"]
    example = ssdp["m_search_example"].replace("\n", "\r\n").encode("ascii")
    assert example == m_search("urn:av-openhome-org:service:Product:1")
    assert ssdp["multicast_group"] == "239.255.255.250"
    assert ssdp["port"] == 1900
    targets = spec["device"]["identification"]["ssdp_search_targets"]
    assert "urn:av-openhome-org:service:Product:1" in targets


# --------------------------------------------------------------------------
# Honesty: services, verification and the shutdown record
# --------------------------------------------------------------------------


def test_commands_are_no_surer_than_the_service_they_call(spec, soap_commands):
    """A command on a `hypothesis` OpenHome service is itself a hypothesis."""
    services = {
        entry["service_type"]: entry
        for entry in spec["protocol_details"]["openhome"]["services"]
    }
    upnp_av = set(spec["protocol_details"]["upnp_av"]["services"])
    for name, command in soap_commands.items():
        service = command["service"]
        if service in upnp_av:
            continue
        assert service in services, f"{name}: {service} is not described in protocol_details.openhome"
        assert STRENGTH[command["verification"]] <= STRENGTH[services[service]["verification"]], (
            f"{name}: graded {command['verification']} but its service is "
            f"{services[service]['verification']}"
        )


def test_unverified_services_are_graded_hypothesis(spec):
    for entry in spec["protocol_details"]["openhome"]["services"]:
        if entry["present_on_auralic"] == "unverified":
            assert entry["verification"] == "hypothesis", entry["service_type"]


def test_shutdown_timeline_keeps_its_dates_and_sources(spec):
    timeline = spec["protocol_details"]["vendor_status"]["timeline"]
    by_date = {entry["date"]: entry for entry in timeline}
    for required in ("2025-09-25", "2026-11-24", "2026-11-25"):
        assert required in by_date, f"timeline lost {required}"
    assert "headphonesty.com" in by_date["2026-11-24"]["source"]
    assert "stereonet.com" in by_date["2025-09-25"]["source"]
    for entry in timeline:
        assert entry["source"].startswith("https://"), entry
        assert entry["verification"] in STRENGTH
        # No fact here was observed by this project.
        assert entry["verification"] != "confirmed"


# --------------------------------------------------------------------------
# Clean-room hygiene for this spec and its page
# --------------------------------------------------------------------------

IPV4 = re.compile(r"(?<![\d.])(\d{1,3}(?:\.\d{1,3}){3})(?![\d.])")
DOC_RANGE = (ipaddress.ip_address("192.168.1.50"), ipaddress.ip_address("192.168.1.59"))
ALLOWED_FIXED = {ipaddress.ip_address("239.255.255.250")}  # SSDP multicast group
MAC = re.compile(r"\b[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}\b")


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH], ids=lambda p: p.name)
def test_no_literal_addresses_outside_the_placeholder_range(path):
    text = path.read_text(encoding="utf-8")
    for literal in IPV4.findall(text):
        address = ipaddress.ip_address(literal)
        if address in ALLOWED_FIXED:
            continue
        assert DOC_RANGE[0] <= address <= DOC_RANGE[1], f"{path.name}: {literal}"
    assert not MAC.findall(text), f"{path.name}: MAC-shaped literal"


@pytest.mark.parametrize("path", [SPEC_PATH, DOC_PATH], ids=lambda p: p.name)
def test_no_vendor_binary_or_source_names(path):
    """The community rebuild names the vendor app's native library; that file
    name is the closed app's internal structure, not a protocol fact."""
    text = path.read_text(encoding="utf-8")
    assert not re.search(r"\blib\w+\.so\b", text)
    assert not re.search(r"\bcom\.auralic\.", text, re.IGNORECASE)
