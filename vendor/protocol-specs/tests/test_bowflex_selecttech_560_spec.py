#!/usr/bin/env python3
"""Independent checks of the BowFlex SelectTech 560 spec (stdlib + yaml only).

The spec carries no byte formats, so there is no codec to transcribe. What it
does state as fact is checked here from first principles:

- every UUID is canonical lowercase and the GATT table is the thirteen
  characteristics on one vendor service;
- the RFC 4122 version-1 timestamps the spec quotes are reproduced with the
  standard library's ``uuid`` module, including the claim that the
  challenge-key characteristic is about fourteen months newer than the rest;
- the 16 weight steps are internally consistent (lb to kg);
- nothing in the spec invents an opcode, parser or entity, and no vendor
  codename survives in the spec or its page.
"""

import datetime
import re
import uuid
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs/devices/bowflex-selecttech-560.yaml"
DOC_PATH = ROOT / "docs/devices/bowflex-selecttech-560.md"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
DETAILS = SPEC["protocol_details"]

SERVICE = "47b4f720-b4b1-11e3-821e-0002a5d5c51b"
CHALLENGE = "41447ab0-063a-11e5-a6c0-1697f925ec7b"
CANONICAL = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
)
# RFC 4122 epoch for version-1 timestamps (100 ns ticks).
GREGORIAN = datetime.datetime(1582, 10, 15, tzinfo=datetime.timezone.utc)


def v1_date(value):
    u = uuid.UUID(value)
    assert u.version == 1, f"{value} is not a version-1 UUID"
    return (GREGORIAN + datetime.timedelta(microseconds=u.time // 10)).date()


def vendor_service():
    (svc,) = [s for s in SPEC["services"] if s["uuid"] == SERVICE]
    return svc


def test_one_vendor_service_with_thirteen_characteristics():
    assert [s["uuid"] for s in SPEC["services"]] == [SERVICE]
    chars = vendor_service()["characteristics"]
    uuids = [c["uuid"] for c in chars]
    assert len(uuids) == 13 and len(set(uuids)) == 13
    for value in [SERVICE, *uuids]:
        assert CANONICAL.match(value), value
    # Twelve share the service's node; only the challenge key does not.
    off_base = [u for u in uuids if not u.endswith("-0002a5d5c51b")]
    assert off_base == [CHALLENGE]


def test_characteristics_are_named_by_role():
    names = {c["name"] for c in vendor_service()["characteristics"]}
    assert names == {
        "App command", "Battery level", "Challenge key", "Countdown",
        "Event", "Idle timeout", "Play sound", "Position", "Rep count",
        "Selected weight", "Set-start countdown", "Sleep timeout",
        "Sound state",
    }


def test_no_vendor_codename_in_spec_or_page():
    """The app's internal codename may appear only inside its package ID."""
    for path in (SPEC_PATH, DOC_PATH):
        text = path.read_text(encoding="utf-8")
        text = text.replace("com.veuxlabs.titan.android", "<package>")
        assert not re.search(r"titan", text, re.IGNORECASE), path.name


def test_uuid_generation_dates_reproduce():
    vectors = DETAILS["uuid_generation"]["vectors"]
    assert vectors
    for vec in vectors:
        assert vec["version"] == 1
        assert v1_date(vec["uuid"]).isoformat() == vec["generated_utc_date"]


def test_every_base_uuid_predates_the_challenge_key_by_over_a_year():
    challenge = v1_date(CHALLENGE)
    others = [
        c["uuid"] for c in vendor_service()["characteristics"]
        if c["uuid"] != CHALLENGE
    ] + [SERVICE]
    dates = [v1_date(u) for u in others]
    assert all(datetime.date(2014, 3, 1) <= d <= datetime.date(2014, 6, 30) for d in dates)
    newest = max(dates)
    # "about fourteen months" in the spec: 11 to 15 months is the honest band.
    gap_days = (challenge - newest).days
    assert 330 <= gap_days <= 460, gap_days
    assert 13 <= round((challenge - v1_date(SERVICE)).days / 30.44) <= 15


def test_weight_steps_are_consistent():
    steps = DETAILS["weight_steps"]
    lb, kg = steps["lb"], steps["kg"]
    assert len(lb) == len(kg) == 16
    assert lb[0] == 5 and lb[-1] == 60
    assert lb == sorted(lb) and kg == sorted(kg)
    for pounds, kilos in zip(lb, kg, strict=True):
        # Printed values are rounded, and a few are off by up to ~0.3 kg.
        assert abs(pounds * 0.45359237 - kilos) <= 0.35, (pounds, kilos)


def test_nothing_is_invented():
    """No opcode, parser, entity or initialization without a known format."""
    for char in vendor_service()["characteristics"]:
        assert char["properties"] == [], char["name"]
        for key in ("commands", "format", "format_match"):
            assert key not in char, (char["name"], key)
    for key in ("commands", "entities", "initialization", "payload_formats"):
        assert key not in SPEC, key


def test_identify_only_untested_and_no_actuation():
    device = SPEC["device"]
    assert device["integration"] == "identify_only"
    assert device["testing"]["status"] == "untested"
    assert device["pairing"]["required"] == "unknown"
    assert DETAILS["challenge_handshake"]["status"] == "unknown"
    # The selector is mechanical: no weight-change command exists to flag
    # advanced, and test_nothing_is_invented shows no command is declared.
    assert "NO ACTUATION" in device["notes"]


def test_shared_suffix_is_never_a_matcher():
    ident = SPEC["device"]["identification"]
    assert ident["service_uuids"] == [SERVICE]
    for method in SPEC["device"]["discovery"]["methods"]:
        assert method["verification"] == "hypothesis"
        for value in method["ble"].get("service_uuids", []):
            assert value == SERVICE
