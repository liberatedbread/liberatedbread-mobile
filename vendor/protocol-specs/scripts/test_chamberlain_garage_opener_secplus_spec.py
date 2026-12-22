# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Static Security+ 3.0 evidence boundaries; no pairing or door actuation."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = (
    ROOT / "device-specs" / "devices" / "chamberlain-garage-opener-secplus.yaml"
)
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


def test_security_plus_3_negative_is_scoped_to_recovered_evidence():
    details = SPEC["protocol_details"]["security_plus_3"]
    assert details["verification"] == "reported"
    assert "not a proof" in details["scope"]
    assert details["software_client_recovered"] is False
    assert details["ble_enrollment_protocol_recovered"] is False
    assert details["ble_session_protocol_recovered"] is False
    assert details["ratgdo_gdolib_path_recovered"] is False
    assert "no app-side GATT" in details["app_qr_auto_learn"]

    notes = SPEC["device"]["notes"]
    assert "NOT locally controllable" not in notes
    assert "by anyone" not in notes
    assert "not a claim that local control is impossible" in notes


def test_no_security_plus_3_gatt_enrollment_or_generic_handler_exists():
    assert "services" not in SPEC
    assert "commands" not in SPEC
    assert "protocol_handler" not in SPEC
    assert "entities" not in SPEC
    assert not list((ROOT / "device-specs" / "devices").glob("myq-security3-ble*"))

    details = SPEC["protocol_details"]["security_plus_3"]
    assert details["ble_enrollment_protocol_recovered"] is False
    assert details["ble_session_protocol_recovered"] is False
    messages = SPEC["bus"]["messages"]
    assert {message["name"] for message in messages} == {
        "door_command (toggle)",
        "status_report",
    }
    assert all("enroll" not in message["name"].lower() for message in messages)
    assert all("Security+ 3.0" not in message["notes"] for message in messages)


def test_remote_contact_bridge_is_unverified_and_not_a_control_recipe():
    fallback = SPEC["protocol_details"]["security_plus_3"][
        "remote_contact_bridge"
    ]
    assert fallback["status"] == "unverified_hardware_fallback"
    assert fallback["hardware_verified_by_this_project"] is False
    assert fallback["requires_separately_paired_remote"] is True
    assert fallback["door_button_actuation_only"] is True
    assert fallback["opener_status"] is False
    assert fallback["light_control"] is False
    assert fallback["lock_control"] is False
    assert fallback["security_plus_3_session_or_key_export"] is False
    assert fallback["control_recipe_provided"] is False
    assert "steps" not in fallback
    assert "procedure" not in fallback


def test_guide_preserves_wired_coverage_and_fallback_limits():
    guide = " ".join(
        (ROOT / "docs" / "devices" / "chamberlain-garage-opener-secplus.md")
        .read_text(encoding="utf-8")
        .split()
    )
    assert "1200 baud, 8E1" in guide
    assert "9600 baud, 8N1, 19-byte packets" in guide
    assert "not a claim that local control is impossible" in guide
    assert "no opener status, light control, lock control, or session/key" in guide
    assert "no pairing, wiring, replay, or actuation instructions" in guide
