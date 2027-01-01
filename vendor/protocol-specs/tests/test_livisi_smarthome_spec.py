# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Checks that the LIVISI SmartHome spec can be implemented from the YAML alone.

The code below transcribes only what `device-specs/devices/livisi-smarthome.yaml`
says, using nothing but the standard library and PyYAML. It covers the token
login's client credentials, how every action body renders from its declared
parameters, the per-generation status shapes the sensors read, and the event
frame a WebSocket client parses. Nothing here talks to a controller.
"""

from __future__ import annotations

import base64
import json
import re
from pathlib import Path

import pytest
import yaml

SPEC_PATH = (
    Path(__file__).resolve().parent.parent
    / "device-specs" / "devices" / "livisi-smarthome.yaml"
)
PLACEHOLDER = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)\}")

# The values each command's `example_notes` says its example was rendered with.
EXAMPLE_VALUES = {
    "get_token": {"password": "Example-Pass1!"},
    "initialize_accountless": {},
    "refresh_token": {"refresh_token": "<synthetic-refresh-token>"},
    "switch_on": {"capability_id": "0123456789abcdef0123456789abcdef"},
    "switch_off": {"capability_id": "0123456789abcdef0123456789abcdef"},
    "set_dim_level": {"capability_id": "0123456789abcdef0123456789abcdef", "dim_level": 60},
    "set_shutter_level": {"capability_id": "0123456789abcdef0123456789abcdef", "shutter_level": 40},
    "shutter_up": {"capability_id": "0123456789abcdef0123456789abcdef"},
    "shutter_down": {"capability_id": "0123456789abcdef0123456789abcdef"},
    "shutter_stop": {"capability_id": "0123456789abcdef0123456789abcdef"},
    "set_thermostat_point_temperature": {
        "capability_id": "0123456789abcdef0123456789abcdef", "point_temperature": 21.5},
    "set_room_setpoint": {
        "capability_id": "0123456789abcdef0123456789abcdef", "setpoint_temperature": 20},
    "set_room_setpoint_classic": {
        "capability_id": "0123456789abcdef0123456789abcdef", "point_temperature": 20},
    "set_operation_mode": {
        "capability_id": "0123456789abcdef0123456789abcdef", "operation_mode": "Auto"},
    "set_variable": {"capability_id": "0123456789abcdef0123456789abcdef", "value": True},
    "set_siren_channel": {
        "capability_id": "0123456789abcdef0123456789abcdef", "active_channel": "Notification"},
    "restart_controller": {"device_id": "fedcba9876543210fedcba9876543210"},
}


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def render(template: str, parameters: dict, values: dict) -> str:
    """Substitute by declared type: strings JSON-escaped (the template supplies
    the quotes), numbers and booleans as JSON literals."""

    def one(match: re.Match) -> str:
        name = match.group(1)
        value = values[name]
        declared = parameters[name]["type"]
        if declared == "string":
            return json.dumps(value)[1:-1]
        if declared == "boolean":
            return "true" if value else "false"
        return json.dumps(value)

    return PLACEHOLDER.sub(one, template)


def test_client_basic_is_the_published_constant(spec):
    scheme = spec["auth_schemes"]["client_basic"]
    token = base64.b64encode(
        f"{scheme['username']}:{scheme['password']}".encode()
    ).decode()
    assert token == "Y2xpZW50SWQ6Y2xpZW50UGFzcw=="
    assert token in scheme["description"]


def test_every_body_renders_to_its_example(spec):
    rendered = 0
    for name, command in spec["commands"].items():
        body = command.get("body")
        if body is None:
            continue
        values = EXAMPLE_VALUES[name]
        out = render(body, command.get("parameters") or {}, values)
        assert json.loads(out) == json.loads(command["example_body"]), name
        rendered += 1
    assert rendered == len(EXAMPLE_VALUES)


def test_every_placeholder_is_declared(spec):
    issued = set()
    for method in spec["device"]["setup"]["methods"]:
        issued |= set(method.get("issues_credentials") or {})
    for name, command in spec["commands"].items():
        params = set(command.get("parameters") or {})
        texts = [command.get("path", ""), command.get("body", "")]
        texts += list((command.get("headers") or {}).values())
        for text in texts:
            for placeholder in PLACEHOLDER.findall(text):
                assert placeholder in params, (name, placeholder)
        for param in (command.get("parameters") or {}).values():
            source = param.get("source", "")
            if source.startswith("credential:"):
                assert source.split(":", 1)[1] in issued
    ws_path = spec["websocket"]["connect"]["path"]
    assert set(PLACEHOLDER.findall(ws_path)) == {"access_token"} <= issued


def test_a_password_with_json_metacharacters_still_renders(spec):
    command = spec["commands"]["get_token"]
    tricky = 'Pa"ss\\word-12!'
    out = json.loads(render(command["body"], command["parameters"], {"password": tricky}))
    assert out == {"username": "admin", "password": tricky, "grant_type": "password"}


def test_primary_login_requires_access_token_but_not_refresh_token(spec):
    primary = spec["device"]["setup"]["methods"][0]
    issued = primary["issues_credentials"]
    access = issued["access_token"]
    assert access["command"] == "get_token"
    assert "refresh_token" not in issued

    alternative = spec["device"]["setup"]["methods"][1]
    refresh = alternative["issues_credentials"]["refresh_token"]
    assert refresh["command"] == "get_token"
    token_endpoint = next(e for e in spec["http_endpoints"] if e["path"] == "/auth/token")
    reply = json.loads(token_endpoint["response_body"]["example"])
    assert reply[access["reply_path"]] == "<synthetic-access-token>"
    assert reply[refresh["reply_path"]] == "<synthetic-refresh-token>"
    assert "scoped to" in token_endpoint["description"]
    assert "fields beyond access_token are" in token_endpoint["description"]
    assert "unknown" in token_endpoint["description"]
    assert spec["auth_schemes"]["bearer"]["headers"]["Authorization"] == "Bearer {access_token}"


def test_event_ports_follow_the_generation(spec):
    connect = spec["websocket"]["connect"]
    assert (connect["port"], connect["fallback"]["port"]) == (9090, 8080)
    assert spec["device"]["identification"]["default_port"] == 8080
    probes = {
        v["model"]: v["identification"]["state_probe"]["value_contains"]["controllerType"]
        for v in spec["device"]["variants"]
    }
    assert probes == {"SHC 1 (Classic)": "Classic", "SHC 2": "Avatar"}


def resolve(document, path: str):
    for part in path.split("."):
        if not isinstance(document, dict) or part not in document:
            return None
        document = document[part]
    return document


def test_status_sensors_read_both_generations(spec):
    shc1 = json.loads(next(e for e in spec["http_endpoints"] if e["path"] == "/status")
                      ["response_body"]["example"])
    shc2 = json.loads(spec["payload_formats"]["StatusReply"]["example"])
    assert shc1["controllerType"] == "Classic" and shc2["controllerType"] == "Avatar"
    for entity in spec["entities"]:
        mapping = entity["state_mapping"]
        for reply in (shc1, shc2):
            value = resolve(reply, mapping["value"])
            if value is None and "value_fallback" in mapping:
                value = resolve(reply, mapping["value_fallback"]["path"])
            assert value is not None, (entity["name"], reply)


def test_payload_examples_parse_and_carry_their_fields(spec):
    formats = spec["payload_formats"]
    for fmt in formats.values():
        json.loads(fmt["example"])
    for name in ("ErrorReply", "ActionReply", "ActionRequest", "Event"):
        example = json.loads(formats[name]["example"])
        required = {f["name"] for f in formats[name]["fields"]} - {"messages", "data"}
        assert required <= set(example), name
    for name in ("DeviceList", "CapabilityList", "MessageList"):
        example = json.loads(formats[name]["example"])
        assert isinstance(example, list) and example, name
        names = {f["name"] for f in formats[name]["fields"]}
        present = set().union(*(set(item) for item in example))
        assert names <= present, (name, names - present)


def test_error_codes_drive_token_refresh(spec):
    codes = {int(k) for k in spec["payload_formats"]["ErrorReply"]["values"]}
    assert {2003, 2007, 2009} <= codes
    example = json.loads(spec["payload_formats"]["ErrorReply"]["example"])
    assert example["errorcode"] == 2007


def test_an_event_maps_onto_a_known_capability_property(spec):
    formats = spec["payload_formats"]
    event = json.loads(formats["Event"]["example"])
    assert event["type"] == "StateChanged"
    capability_id = event["source"].removeprefix("/capability/")
    capabilities = json.loads(formats["CapabilityList"]["example"])
    assert capability_id in {c["id"] for c in capabilities}
    known = {f["name"] for f in formats["CapabilityState"]["fields"]}
    assert set(event["properties"]) <= known
    switch_on = json.loads(spec["commands"]["switch_on"]["example_body"])
    assert switch_on["target"] == event["source"]
    assert set(switch_on["params"]) <= known


def test_accountless_scope_cold_boot_and_real_initialization_sequence(spec):
    lifecycle = spec["protocol_details"]["accountless_first_time_setup"]
    assert lifecycle["verification"] == "reported"
    assert lifecycle["applies_to"] == {
        "classic": {"app_version": "3.1.1111.0"},
        "shc2": {"shca_core_version": "1.2.44.498"},
    }
    assert lifecycle["arbitrary_older_firmware_supported"] is False
    assert lifecycle["physical_cold_boot_verified"] is False
    assert lifecycle["wanless_cold_boot_guaranteed"] is False
    caveats = " ".join(lifecycle["classic_startup_caveats"])
    for expected in ("NTP", "update", "registration", "master-key"):
        assert expected in caveats
    assert lifecycle["local_only_flag_is_not_wanless_boot_proof"] is True

    sequence = lifecycle["sequence"]
    assert [step["operation"] for step in sequence] == [
        "physical_confirmation",
        "password_change",
        "password_grant",
        "initialize_accountless",
        "settle_after_initialize",
        "refresh_token",
    ]
    assert sequence[2]["result"] == "restricted_pre_tac_access_token"
    assert sequence[3]["path"] == "/user/initializeshc"
    assert sequence[3]["body"] == {"tacAccepted": True}
    assert sequence[3]["authorization"] == "pre_tac_bearer"
    assert sequence[4]["delay_seconds"] == 12
    assert sequence[4]["verification"] == "reported"
    assert sequence[4]["hardware_necessity"] == "unverified"
    assert sequence[5]["result"] == "full_admin_authorization"
    assert spec["commands"]["initialize_accountless"]["advanced"] is True
    assert spec["commands"]["refresh_token"]["path"] == "/auth/token"
    assert "12 seconds" in spec["commands"]["refresh_token"]["description"]
    assert "unverified" in spec["commands"]["refresh_token"]["description"]

    guide = " ".join(
        (SPEC_PATH.parents[2] / "docs" / "devices" / "livisi-smarthome.md")
        .read_text(encoding="utf-8")
        .split()
    )
    assert "Classic 3.1.1111.0" in guide
    assert "shca-core` 1.2.44.498" in guide
    assert "not a WAN-less cold-boot guarantee" in guide
    assert "pre_tac_access_token" in guide
    assert "12 seconds" in guide
    assert "hardware requires it is unverified" in guide
    assert '"grant_type":"refresh_token"' in guide


def assert_command_requirements_satisfied(spec, command_name, available):
    command = spec["commands"][command_name]
    for scheme_name in command.get("auth") or []:
        scheme = spec["auth_schemes"][scheme_name]
        credential = scheme.get("credential")
        if credential is not None:
            assert credential in available, (
                command_name,
                scheme_name,
                credential,
                sorted(available),
            )
            placeholders = set(
                PLACEHOLDER.findall(" ".join((scheme.get("headers") or {}).values()))
            )
            assert placeholders == {credential}
    for parameter in (command.get("parameters") or {}).values():
        source = parameter.get("source") or ""
        if source.startswith("credential:"):
            credential = source.split(":", 1)[1]
            assert credential in available, (command_name, credential)


def test_alternative_auth_schemes_resolve_in_step_order(spec):
    methods = spec["device"]["setup"]["methods"]
    primary, alternative = methods[:2]
    assert "refresh_token" not in primary["issues_credentials"]
    issued = alternative["issues_credentials"]
    assert issued["pre_tac_access_token"]["command"] == "get_token"
    assert issued["pre_tac_access_token"]["reply_path"] == "access_token"
    assert issued["refresh_token"]["command"] == "get_token"
    assert issued["access_token"]["command"] == "refresh_token"
    assert issued["access_token"]["reply_path"] == "access_token"

    available = {"local_password"}
    sequence = spec["protocol_details"]["accountless_first_time_setup"]["sequence"]
    for step in sequence:
        if step["operation"] == "settle_after_initialize":
            assert step["delay_seconds"] == 12
            assert step["hardware_necessity"] == "unverified"
            continue
        command_name = step.get("command")
        if command_name is None:
            continue
        command = spec["commands"][command_name]
        if "authorization" in step:
            assert step["authorization"] in command["auth"]
        assert_command_requirements_satisfied(spec, command_name, available)
        if command_name == "initialize_accountless":
            assert command["auth"] == ["pre_tac_bearer"]
            assert "pre_tac_access_token" in available
            assert "access_token" not in available
        for credential, definition in issued.items():
            if definition.get("command") == command_name:
                available.add(credential)
        if command_name == "get_token":
            assert {"pre_tac_access_token", "refresh_token"} <= available
            assert "access_token" not in available
        if command_name == "refresh_token":
            assert "access_token" in available

    assert_command_requirements_satisfied(spec, "get_status", available)


def authorization_after(operations):
    token = None
    initialized = False
    for operation in operations:
        if operation == "password_grant":
            token = "pre_tac"
        elif operation == "initialize_accountless" and token == "pre_tac":
            initialized = True
        elif (
            operation == "refresh_token"
            and token == "pre_tac"
            and initialized
        ):
            token = "post_tac_refresh"
    return token


def test_synthetic_pre_post_tac_claims_require_ordered_refresh(spec):
    lifecycle = spec["protocol_details"]["accountless_first_time_setup"]
    fixtures = lifecycle["token_claim_fixtures"]
    assert "not vendor claim schemas" in fixtures["fixture_scope"]
    pre = fixtures["pre_tac"]
    post = fixtures["post_tac_refresh"]
    assert pre["authorization"] == "restricted"
    assert pre["device"] is None
    assert post["authorization"] == "full_admin"
    assert post["device"] == "<synthetic-controller-serial>"
    assert post["exp"] > pre["exp"]

    operations = [step["operation"] for step in lifecycle["sequence"]]
    assert authorization_after(operations[:3]) == "pre_tac"
    assert fixtures[authorization_after(operations[:3])]["authorization"] == (
        "restricted"
    )
    assert authorization_after(operations[:4]) == "pre_tac"
    assert authorization_after(operations[:5]) == "pre_tac"
    assert authorization_after(operations) == "post_tac_refresh"
    assert fixtures[authorization_after(operations)]["authorization"] == (
        "full_admin"
    )
    assert authorization_after(["password_grant", "refresh_token"]) == "pre_tac"


def password_grant_outcome(context):
    if context["registered"] and not context["local_access_enabled"]:
        return "rejected"
    return "local_credential_check"


def test_registered_shc2_local_disabled_rejects_password_grant(spec):
    auth = spec["protocol_details"]["authentication"]
    rejected = auth["registered_shc2_local_disabled"]
    assert password_grant_outcome(rejected) == "rejected"
    assert rejected["password_grant"] == "rejected"
    assert rejected["bypass_documented"] is False
    assert password_grant_outcome(
        {"registered": False, "local_access_enabled": False}
    ) == "local_credential_check"
    assert password_grant_outcome(
        {"registered": True, "local_access_enabled": True}
    ) == "local_credential_check"


def test_password_recovery_is_physical_and_distinct_from_factory_reset(spec):
    recovery = spec["protocol_details"]["password_recovery"]
    assert recovery["verification"] == "reported"
    assert recovery["factory_reset"] is False
    assert recovery["physical_confirmation_required"] is True
    assert recovery["classic"]["window_seconds"] == 300
    assert recovery["classic"]["reset"]["path"] == "/user/admin/password/reset"
    assert recovery["shc2"]["default_user_recreated"] is True
    assert recovery["shc2"]["old_tokens_invalidated"] is True
    assert "Not established" in recovery["shc2"]["button_hold_timing"]
    assert "hold_seconds" not in yaml.safe_dump(recovery)
    reset = spec["device"]["setup"]["factory_reset"]
    assert reset["applicable"] is True
    assert {m for p in reset["procedures"] for m in p["applies_to"]} == {
        "SHC 1 (Classic)",
        "SHC 2",
    }
    assert all(p["verified"] is False and p["basis"] for p in reset["procedures"])


def test_jwt_examples_do_not_imply_hs256_or_resolve_shc2(spec):
    auth = spec["protocol_details"]["authentication"]
    assert "RSA/SHA-256" in auth["classic_jwt"]["signing"]
    assert auth["shc2_jwt"]["signing_algorithm"] == "unresolved"
    assert auth["shc2_jwt"]["key_provenance_and_storage"] == "unresolved"

    guide_path = SPEC_PATH.parents[2] / "docs" / "devices" / "livisi-smarthome.md"
    for path in (SPEC_PATH, guide_path):
        text = path.read_text(encoding="utf-8")
        assert "HS256" not in text
        assert "eyJhbGciOiJIUzI1NiJ9" not in text
    token_endpoint = next(e for e in spec["http_endpoints"] if e["path"] == "/auth/token")
    example = json.loads(token_endpoint["response_body"]["example"])
    assert example["access_token"] == "<synthetic-access-token>"
    assert example["refresh_token"] == "<synthetic-refresh-token>"


def test_no_set_local_access_runtime_control(spec):
    runtime = yaml.safe_dump(
        {"commands": spec["commands"], "http_endpoints": spec["http_endpoints"]}
    )
    assert "SetLocalAccess" not in runtime
    auth = spec["protocol_details"]["authentication"]
    assert auth["runtime_local_access_control_exposed"] is False
    assert auth["registered_shc2_local_disabled"]["bypass_documented"] is False
