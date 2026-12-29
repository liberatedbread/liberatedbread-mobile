# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Holds the Daikin Wi-Fi adapter spec to its own worked examples.

`device-specs/devices/daikin-wifi-adapters.yaml` documents three dialects:
the classic key=value HTTP API (BRP069A/B, BRP072A), the same API over
HTTPS with a registered terminal UUID (BRP072C), and the firmware-2.8 JSON
API at /dsiot/multireq (Onecta-era BRP069C/BRP084). This module transcribes
what the spec says with the standard library alone -- the key=value reply
grammar, the read-modify-write rule for set_control_info, the per-mode
memory substitution, the swing split, the hex encodings of the JSON API --
and checks the transcription against the replies and requests the spec
publishes. It imports none of this repository's code.

Every example in the spec is invented (RFC 7042 documentation MAC, a fake
key and UUID), and the last tests make sure it stays that way.
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from urllib.parse import unquote

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "daikin-wifi-adapters.yaml"
DOC_PATH = REPO_ROOT / "docs" / "devices" / "daikin-wifi-adapters.md"
PLACEHOLDER = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")
STATE_SOURCE = re.compile(r"^state:([a-z_]+)\.([A-Za-z0-9_]+)$")

CLASSIC = ["BRP069A4x", "BRP069B4x", "BRP072A42", "BRP072A43", "BRP072C42"]
SET_CONTROL = ["turn_on", "turn_off", "set_temperature", "set_hvac_mode",
               "set_fan_mode", "set_swing"]


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def endpoints(spec) -> dict:
    return {e["path"]: e for e in spec["http_endpoints"]}


@pytest.fixture(scope="module")
def classic(spec) -> dict:
    return spec["protocol_details"]["daikin_http"]


# --- the key=value grammar (payload_formats.DaikinKeyValue.parse_rules) ----

def parse_kv(body: str) -> dict[str, str]:
    """Split on ',', then on the first '='; ret must be OK."""
    fields = {}
    for part in body.split(","):
        key, sep, value = part.partition("=")
        assert sep, f"field without '=': {part!r}"
        fields[key] = value
    assert next(iter(fields)) == "ret", "ret is the first field"
    if fields.pop("ret") != "OK":
        return {}
    return fields


def control_info(spec) -> dict[str, str]:
    return parse_kv(spec["payload_formats"]["ControlInfo"]["example"])


def render(command: dict, chosen: dict[str, str], state: dict[str, str]) -> str:
    """Fill a set command the way the spec says: chosen values first, then
    each `state:get_control_info.<field>` source from the read-back."""
    params = command.get("parameters") or {}
    values = {}
    for name in PLACEHOLDER.findall(command["path"]):
        if name in chosen:
            values[name] = chosen[name]
            continue
        source = params[name]["source"]
        match = STATE_SOURCE.match(source)
        assert match and match.group(1) == "get_control_info", source
        values[name] = state[match.group(2)]
    path = PLACEHOLDER.sub(lambda m: str(values[m.group(1)]), command["path"])
    return f"{command['method']} {path} HTTP/1.1"


# --- identity and discovery -------------------------------------------------

def test_spec_identifies_as_local_http_climate(spec):
    device = spec["device"]
    assert device["protocol"] == "wifi"
    assert device["transport"] == "http"
    assert device["category"] == "climate"
    assert device["testing"]["status"] == "untested"
    assert device["identification"]["default_port"] == 80
    assert device["identification"]["mdns_service_type"] == "_dkapi._tcp.local."


def test_discovery_probe_is_the_ascii_basic_info_request(spec):
    method = spec["device"]["discovery"]["methods"][0]
    udp = method["udp_broadcast"]
    assert bytes.fromhex(udp["probe_hex"]).decode("ascii") == "DAIKIN_UDP/common/basic_info"
    assert len(bytes.fromhex(udp["probe_hex"])) == 28
    assert (udp["port"], udp["listen_port"]) == (30050, 30000)
    assert udp["delimiter"] == ","
    # The only positional fact the reply has: it starts with ret=OK.
    assert udp["response_match"] == [
        {"source": "field:0", "match": "exact", "value": "ret=OK",
         "description": udp["response_match"][0]["description"]}
    ]


def test_basic_info_example_yields_the_documented_identity(spec, endpoints):
    body = endpoints["/common/basic_info"]["response_body"]["example"]
    assert body == spec["payload_formats"]["BasicInfo"]["example"]
    info = parse_kv(body)
    assert re.fullmatch(r"[0-9A-F]{12}", info["mac"])
    assert unquote(info["name"]) == "Living"
    assert info["type"] == "aircon"
    assert int(info["radio1"]) < 0
    # Every field BasicInfo documents by name is present in the example,
    # except the Onecta-only `protocol` key.
    documented = {f["name"] for f in spec["payload_formats"]["BasicInfo"]["fields"]}
    assert documented - set(info) == {"protocol"}


def generation(reply: str | None, basic_info_ok: bool, dsiot_ok: bool) -> str:
    """protocol_details.generation_rules, transcribed (no key supplied)."""
    if dsiot_ok:
        return "dsiot"
    if basic_info_ok:
        return "classic"
    fields = parse_kv(reply) if reply else {}
    if fields.get("protocol") == "DGC":
        major, minor = (int(p) for p in fields["ver"].split("_")[:2])
        if (major, minor) < (2, 8):
            return "no_local_api"
    return "unknown"


@pytest.mark.parametrize("reply, basic, dsiot, expected", [
    ("ret=OK,type=GPF,protocol=DGC,ver=2_6_2,mac=00005E005302", False, False, "no_local_api"),
    ("ret=OK,type=GPF,protocol=DGC,ver=2_6_3,mac=00005E005303", False, False, "no_local_api"),
    ("ret=OK,type=GPF,protocol=DGC,ver=2_8_0,mac=00005E005304", False, True, "dsiot"),
    ("ret=OK,type=aircon,ver=1_2_54,mac=00005E005301", True, False, "classic"),
])
def test_generation_rules_sort_the_adapters(spec, reply, basic, dsiot, expected):
    rules = spec["protocol_details"]["generation_rules"]["steps"]
    assert any("2_8" in step for step in rules)
    assert generation(reply, basic, dsiot) == expected


# --- classic control ----------------------------------------------------------

def test_every_example_reply_parses_as_ret_ok(spec, endpoints):
    examples = [e["response_body"]["example"] for e in endpoints.values()
                if e.get("response_body", {}).get("content_type") == "text/plain"]
    examples += [f["example"] for f in spec["payload_formats"].values()]
    assert len(examples) >= 8
    for body in examples:
        assert parse_kv(body), body


@pytest.mark.parametrize("name, chosen", [
    ("turn_on", {}),
    ("turn_off", {}),
    ("set_temperature", {"stemp": "22.5"}),
    ("set_fan_mode", {"f_rate": "B"}),
    ("set_swing", {"f_dir": "3"}),
])
def test_set_commands_render_from_the_control_info_example(spec, name, chosen):
    """The read-modify-write rule reproduces each command's example_body."""
    command = spec["commands"][name]
    assert render(command, chosen, control_info(spec)) == command["example_body"]


def test_every_set_command_carries_the_mandatory_fields(spec):
    for name in SET_CONTROL:
        query = spec["commands"][name]["path"].split("?", 1)[1]
        keys = [pair.split("=")[0] for pair in query.split("&")]
        assert keys == ["pow", "mode", "stemp", "shum", "f_rate", "f_dir"], name


def resolve_target_mode_sources(lookup: dict, mode: str, state: dict[str, str]) -> dict[str, str]:
    """Apply protocol_details.daikin_http.mode_memory.target_mode_sources:
    each listed parameter takes the target mode's field when the read-back
    carries it, and its fallback source otherwise."""
    chosen = {}
    for name, rule in lookup["parameters"].items():
        for source in (rule["prefer"].replace("{mode}", mode), rule["fallback"]):
            match = STATE_SOURCE.match(source)
            assert match and match.group(1) == "get_control_info", source
            if match.group(2) in state:
                chosen[name] = state[match.group(2)]
                break
    return chosen


def test_mode_change_lookup_is_declared_and_consistent(spec, classic):
    lookup = classic["mode_memory"]["target_mode_sources"]
    command = spec["commands"][lookup["command"]]
    params = command["parameters"]
    assert lookup["mode_parameter"] in params
    for name, rule in lookup["parameters"].items():
        # The fallback is the parameter's own declared source.
        assert rule["fallback"] == params[name]["source"], name
        prefix = classic["mode_memory"][name]
        assert rule["prefer"] == f"state:get_control_info.{prefix}{{mode}}", name


def test_mode_change_uses_the_target_modes_memory(spec, classic):
    """Following target_mode_sources reproduces set_hvac_mode's example,
    which substitutes dt4/dh4/dfr4 for heat."""
    lookup = classic["mode_memory"]["target_mode_sources"]
    state = control_info(spec)
    mode = "4"
    chosen = {"mode": mode, **resolve_target_mode_sources(lookup, mode, state)}
    command = spec["commands"]["set_hvac_mode"]
    assert render(command, chosen, state) == command["example_body"]
    # Without the lookup the request would carry cool's 24.0, not heat's 22.0.
    assert render(command, {"mode": mode}, state) != command["example_body"]


def test_leaving_dry_mode_never_sends_the_dry_placeholder(spec, classic):
    lookup = classic["mode_memory"]["target_mode_sources"]
    state = {**control_info(spec), "mode": "2", "stemp": "M", "dt3": "25.0"}
    assert resolve_target_mode_sources(lookup, "3", state)["stemp"] == "25.0"


def test_enum_tables_agree_with_command_parameters(spec, classic):
    enums = classic["enums"]
    commands = spec["commands"]
    assert set(commands["set_fan_mode"]["parameters"]["f_rate"]["enum"]) == set(enums["f_rate"])
    assert set(commands["set_swing"]["parameters"]["f_dir"]["enum"]) == set(enums["f_dir"])
    modes = {k for k, v in enums["mode"].items() if not v.startswith("off")}
    assert set(commands["set_hvac_mode"]["parameters"]["mode"]["enum"]) == modes
    assert {k for k, v in enums["mode"].items() if v == "auto"} == {"0", "1", "7"}
    assert set(commands["set_special_mode"]["parameters"]["kind"]["enum"]) == set(enums["spmode_kind"])


def to_split(f_dir: str, table: dict) -> dict:
    return table["mapping"][f_dir]


def from_split(ud: str, lr: str) -> str:
    return str((ud == "S") * 1 + (lr == "S") * 2)


@pytest.mark.parametrize("f_dir", ["0", "1", "2", "3"])
def test_split_swing_round_trips(classic, f_dir):
    pair = to_split(f_dir, classic["enums"]["f_dir_split"])
    assert from_split(pair["f_dir_ud"], pair["f_dir_lr"]) == f_dir


def decode_monitor(value: str, scale: int) -> float | None:
    """get_monitordata: hex-encoded ASCII decimal, then divided."""
    try:
        return int(bytes.fromhex(value).decode("ascii")) / scale
    except ValueError:
        return None


def test_monitor_data_example_decodes(endpoints):
    description = endpoints["/aircon/get_monitordata"]["description"]
    assert "2b313330" in description and "13.0" in description
    assert decode_monitor("2b313330", 10) == 13.0
    assert decode_monitor("--", 10) is None


def test_energy_examples_decode_in_their_units(endpoints):
    week = parse_kv(endpoints["/aircon/get_week_power"]["response_body"]["example"])
    days = [int(v) for v in week["datas"].split("/")]
    assert len(days) == 7
    assert days[-1] / 1000 == 0.4  # today's Wh as kWh


# --- key auth -----------------------------------------------------------------

def test_register_terminal_example_is_well_formed(spec, classic):
    command = spec["commands"]["register_terminal"]
    key_auth = classic["key_auth"]
    rendered = render(command, {"adapter_key": key_auth["example_key"]}, {})
    assert rendered == command["example_body"]
    assert command["headers"] == {"X-Daikin-uuid": "{terminal_uuid}"}
    uuid = key_auth["example_uuid"]
    assert re.fullmatch(r"[0-9a-f]{32}", uuid)
    assert uuid in command["example_notes"]
    assert command["parameters"]["adapter_key"]["source"] == "credential:adapter_key"
    issued = spec["device"]["setup"]["methods"][0]["issues_credentials"]
    assert "adapter_key" in issued


# --- firmware 2.8 JSON API ------------------------------------------------------

def hex_to_setpoint(value: str) -> float:
    return int(value[:2], 16) / 2


def setpoint_to_hex(celsius: float) -> str:
    return format(int(celsius * 2), "02x")


def hex_le_signed(value: str) -> int:
    return int.from_bytes(bytes.fromhex(value), "little", signed=True)


def test_dsiot_setpoint_encoding_matches_the_spec(spec):
    leaves = spec["protocol_details"]["dsiot"]["leaves"]
    assert "34 = 26.0 C" in leaves["setpoint_cool"]["encoding"]
    assert hex_to_setpoint("34") == 26.0
    assert setpoint_to_hex(26.0) == "34"
    assert setpoint_to_hex(22.5) == "2d"


def test_dsiot_outdoor_temperature_is_little_endian_signed_halves():
    assert hex_le_signed("2200") / 2 == 17.0
    assert hex_le_signed("F6FF") / 2 == -5.0


def walk(node: dict, path: list[str]) -> str:
    for name in path:
        node = next(child for child in node["pch"] if child["pn"] == name)
    return node["pv"]


def test_dsiot_power_bodies_write_the_power_leaf(spec):
    leaves = spec["protocol_details"]["dsiot"]["leaves"]
    path = leaves["power"]["path"].split("/")
    for name, value in (("dsiot_power_on", "01"), ("dsiot_power_off", "00")):
        request = json.loads(spec["commands"][name]["body"])["requests"][0]
        assert request["op"] == 3
        assert request["to"] == "/dsiot/edge/adr_0100.dgc_status"
        assert request["pc"]["pn"] == "dgc_status"
        assert walk(request["pc"], path) == value
        assert leaves["power"]["values"][value] in ("on", "off")


def test_dsiot_read_body_matches_the_endpoint_example(spec, endpoints):
    command = json.loads(spec["commands"]["dsiot_read_status"]["body"])
    example = json.loads(endpoints["/dsiot/multireq"]["request_body"]["example"])
    assert command == example
    assert [r["op"] for r in command["requests"]] == [2, 2, 2, 2]


# --- bindings and clean-room ------------------------------------------------------

def test_entities_bind_only_the_classic_variants(spec):
    models = {v["model"] for v in spec["device"]["variants"]}
    assert set(CLASSIC) <= models
    for entity in spec["entities"]:
        assert entity["variants"] == CLASSIC, entity["name"]


def test_examples_use_only_invented_identifiers(spec):
    text = SPEC_PATH.read_text(encoding="utf-8")
    if DOC_PATH.exists():
        text += DOC_PATH.read_text(encoding="utf-8")
    for mac in re.findall(r"mac=([0-9A-Fa-f]{12})", text):
        assert mac.upper().startswith("00005E0053"), mac
    for address in re.findall(r"\b192\.168\.\d+\.\d+\b", text):
        assert re.fullmatch(r"192\.168\.1\.5\d", address), address
