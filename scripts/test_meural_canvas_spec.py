# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Checks the Netgear Meural Canvas spec against its own worked facts.

The helpers below are a small independent transcription of the Meural local
protocol as the spec documents it: the `{"status","response"}` envelope, the
`/remote/<path>` URL shape, and the parameter substitution for the control
commands. They import none of this repository's code and use only the standard
library, so a pass means the spec's declared endpoints, ranges, enums and the
postcard form reproduce what the prose says — not that any transcription of
ours happens to agree with itself.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "meural-canvas.yaml"
PLACEHOLDER = re.compile(r"\{([A-Za-z0-9_]+)\}")


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def unwrap(envelope: dict) -> object:
    """Read the inner payload the way every /remote/ reader does."""
    assert envelope.get("status") in ("pass", "fail"), envelope
    return envelope["response"]


def render_path(command: dict, **values: object) -> str:
    """Substitute a command's declared parameters into its path."""
    path = command["path"]
    for name in PLACEHOLDER.findall(path):
        path = path.replace("{" + name + "}", str(values[name]))
    return path


def test_spec_identifies_as_local_http_meural(spec):
    device = spec["device"]
    assert device["protocol"] == "wifi"
    assert device["transport"] == "http"
    assert device["category"] == "display"
    assert device["category_hierarchy"] == ["display", "screen"]
    assert device["identification"]["default_port"] == 80
    assert device["identification"]["default_scheme"] == "http"


def test_envelope_unwrap_matches_the_system_example(spec):
    """The system endpoint's own example parses as the documented envelope."""
    import json

    endpoints = {e["name"]: e for e in spec["http_endpoints"]}
    example = endpoints["System status"]["response_body"]["example"]
    envelope = json.loads(example)
    response = unwrap(envelope)
    # The serial is the stable identity; the example must carry it.
    assert "product" in response
    # Backlight is reported as a string in-band; the field declares its range.
    backlight_field = next(
        f
        for f in endpoints["System status"]["response_body"]["fields"]
        if f["name"] == "backlight"
    )
    assert (backlight_field["min"], backlight_field["max"]) == (0, 100)
    assert int(response["backlight"]) <= backlight_field["max"]


def test_every_http_command_targets_a_remote_path(spec):
    for name, command in spec["commands"].items():
        assert command["transport"] == "http", name
        assert command["method"] in ("GET", "POST"), name
        assert command["path"].startswith("/remote/"), name


def test_backlight_range_is_native_percent(spec):
    level = spec["commands"]["set_backlight"]["parameters"]["level"]
    assert (level["min"], level["max"], level["unit"]) == (0, 100, "%")
    assert render_path(spec["commands"]["set_backlight"], level=50) == (
        "/remote/control_command/set_backlight/50"
    )


def test_navigation_keys_render_the_documented_paths(spec):
    commands = spec["commands"]
    assert commands["next_artwork"]["path"].endswith("/set_key/right")
    assert commands["previous_artwork"]["path"].endswith("/set_key/left")
    assert commands["toggle_info_card"]["path"].endswith("/set_key/up")


def test_orientation_enum_drives_the_select(spec):
    orientation = spec["commands"]["set_orientation"]["parameters"]["orientation"]
    assert set(orientation["enum"]) == {"landscape", "portrait"}
    assert render_path(spec["commands"]["set_orientation"], orientation="portrait") == (
        "/remote/control_command/set_orientation/portrait"
    )
    select = next(
        e for e in spec["entities"] if e.get("name") == "Orientation"
    )
    assert select["platform"] == "select"
    assert select["commands"]["select_option"] == "set_orientation"


def test_sd_card_folders_are_low_numbered_galleries(spec):
    """change_gallery reaches the four SD-card folders by id 1-4."""
    gallery = spec["commands"]["change_gallery"]["parameters"]["gallery_id"]
    assert gallery["min"] == 1
    for folder_id in (1, 2, 3, 4):
        assert render_path(
            spec["commands"]["change_gallery"], gallery_id=folder_id
        ) == f"/remote/control_command/change_gallery/{folder_id}"


def test_postcard_is_a_photo_multipart_post(spec):
    endpoints = {e["name"]: e for e in spec["http_endpoints"]}
    postcard = endpoints["Push image (postcard)"]
    assert postcard["method"] == "POST"
    assert postcard["path"] == "/remote/postcard"
    body = postcard["request_body"]
    assert body["content_type"] == "multipart/form-data"
    field_names = {f["name"] for f in body["fields"]}
    assert field_names == {"photo"}
    assert spec["commands"]["push_image"]["path"] == "/remote/postcard"


def test_destructive_endpoints_are_advanced_with_a_reason(spec):
    endpoints = {e["path"]: e for e in spec["http_endpoints"]}
    for path in (
        "/remote/control_command/rtc/{payload}/",
        "/remote/control_command_post/connect_to_new_wifi/",
        "/remote/control_command_post/delete_wifi_connection/",
    ):
        endpoint = endpoints[path]
        assert endpoint.get("advanced") is True, path
        assert endpoint.get("advanced_reason"), path


def test_local_control_needs_no_pairing_or_account(spec):
    pairing = spec["device"]["pairing"]
    assert pairing["required"] is False
    assert pairing["security_mode"] == "none"
    # The account-free SoftAP route is the recommended one.
    methods = spec["device"]["setup"]["methods"]
    primary = next(m for m in methods if m.get("role") == "primary")
    assert primary["type"] == "softap_http"
