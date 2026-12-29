"""Regression tests for advertised-name/service identity collisions."""

import re
from pathlib import Path

from _specs import load_yaml
from catalogue import catalogue as specs

ROOT = Path(__file__).resolve().parents[1]
FFF0 = "0000fff0-0000-1000-8000-00805f9b34fb"
FF00 = "0000ff00-0000-1000-8000-00805f9b34fb"
AF30 = "0000af30-0000-1000-8000-00805f9b34fb"


def test_fff0_is_not_an_identity_signal():
    offenders = []
    paths = list((ROOT / "device-specs" / "devices").glob("*.yaml"))
    paths += list((ROOT / "device-specs" / "examples").glob("*.yaml"))
    for path in paths:
        device = load_yaml(path)["device"]
        if FFF0 in (device.get("identification", {}).get("service_uuids") or []):
            offenders.append(f"{path.stem}: identification")
        for method in device.get("discovery", {}).get("methods") or []:
            if method.get("type") != "ble_scan":
                continue
            if FFF0 in (method.get("ble", {}).get("service_uuids") or []):
                offenders.append(f"{path.stem}: discovery.methods")
    assert not offenders, (
        "FFF0 is shared by unrelated protocols and must not activate a spec. "
        "Keep it in services and use name/GATT/manufacturer evidence instead: "
        + ", ".join(offenders)
    )


SHARED = {FF00, AF30}


def test_shared_services_need_a_name_too():
    offenders = []
    for stem, spec in specs().items():
        device = spec["device"]
        blocks = [device.get("identification") or {}]
        blocks += [
            m.get("ble") or {}
            for m in device.get("discovery", {}).get("methods") or []
            if m.get("type") == "ble_scan"
        ]
        if any(
            SHARED & set(b.get("service_uuids") or []) and not b.get("require_name_and_service")
            for b in blocks
        ):
            offenders.append(stem)
    assert not offenders, "FF00 and AF30 are shared; set require_name_and_service: " + ", ".join(
        offenders
    )


def test_require_name_and_service_is_stated_consistently():
    flagged = set()
    for stem, spec in specs().items():
        device = spec["device"]
        identity = device.get("identification") or {}
        scans = [
            m["ble"]
            for m in device.get("discovery", {}).get("methods") or []
            if m.get("type") == "ble_scan" and m.get("ble")
        ]
        by_service = [b for b in scans if b.get("service_uuids")]
        if not identity.get("require_name_and_service"):
            assert not any(b.get("require_name_and_service") for b in scans), stem
            continue
        flagged.add(stem)
        # A method that still accepted either would undo the rule.
        assert all(b.get("require_name_and_service") for b in by_service), stem
        assert not any(
            b.get("local_name") and not b.get("require_name_and_service") for b in scans
        ), stem
        for ble in by_service:
            assert set(ble["service_uuids"]) <= set(identity["service_uuids"]), stem
        names = {"local_name_prefix", "local_name_prefixes", "local_names"} & set(identity)
        assert names or any(b.get("local_name") for b in scans), stem
    assert {"iledcolor-led-panel", "inkbird-bbq-thermometer", "artiphon-orba-2"} <= flagged


def name_matches(kind, value, name):
    folded, wanted = name.casefold(), value.casefold()
    if kind == "regex":
        return re.search(value, name) is not None
    if kind == "exact":
        return folded == wanted
    return wanted in folded if kind == "contains" else folded.startswith(wanted)


def matches(spec, advertised_name, advertised_services, manufacturer_company_id=None,
            manufacturer_payload=None):
    device = spec["device"]
    identity = device.get("identification") or {}
    prefixes = list(identity.get("local_name_prefixes") or [])
    if identity.get("local_name_prefix"):
        prefixes.append(identity["local_name_prefix"])
    named = any(advertised_name.lower().startswith(p.lower()) for p in prefixes) or any(
        advertised_name.casefold() == value.casefold()
        for value in identity.get("local_names") or []
    )
    served = bool(set(identity.get("service_uuids") or []) & set(advertised_services))
    if (named and served) if identity.get("require_name_and_service") else (named or served):
        return True
    company_ids = set()
    manufacturer = identity.get("manufacturer_data") or {}
    if "company_id" in manufacturer:
        company_ids.add(manufacturer["company_id"])
    company_ids.update(manufacturer.get("additional_company_ids") or [])
    for method in device.get("discovery", {}).get("methods") or []:
        if method.get("type") != "ble_scan":
            continue
        ble = method.get("ble") or {}
        matcher = ble.get("local_name") or {}
        kind = matcher.get("match", "prefix")
        values = matcher.get("values") or ([matcher["value"]] if matcher.get("value") else [])
        named = any(name_matches(kind, value, advertised_name) for value in values)
        served = bool(set(ble.get("service_uuids") or []) & set(advertised_services))
        if (named and served) if ble.get("require_name_and_service") else (named or served):
            return True
        manufacturer = ble.get("manufacturer_data") or {}
        method_ids = set(manufacturer.get("additional_company_ids") or [])
        if "company_id" in manufacturer:
            method_ids.add(manufacturer["company_id"])
        if manufacturer.get("pattern") and manufacturer.get("match", "prefix") == "prefix":
            # A payload prefix narrows the company ID; both must agree.
            if (
                manufacturer_company_id in method_ids
                and manufacturer_payload is not None
                and manufacturer_payload.startswith(bytes.fromhex(manufacturer["pattern"]))
            ):
                return True
            continue
        company_ids.update(method_ids)
    return manufacturer_company_id is not None and manufacturer_company_id in company_ids


def test_ecotech_requires_company_id_despite_shared_mobius_name_and_service():
    spec = specs()["ecotech-mobius"]
    identity = spec["device"]["identification"]
    assert "local_names" not in identity
    assert "local_name_prefix" not in identity
    assert "service_uuids" not in identity
    # 0x0202 is Rigado LLC's SIG ID (a module vendor), so it is never a
    # matcher on its own: only discovery methods narrowed by a model prefix.
    assert "manufacturer_data" not in identity
    service = "01ff0100-ba5e-f4ee-5ca1-eb1e5e4b1ce0"
    for method in spec["device"]["discovery"]["methods"]:
        ble = method["ble"]
        assert "local_name" not in ble
        assert "service_uuids" not in ble
        assert ble["manufacturer_data"]["pattern"]

    radion = bytes.fromhex("b300010000000034125445535453455249414c30303031")
    assert not matches(spec, "MOBIUS", [service])
    assert not matches(spec, "MOBIUS", [service], 0x0001, radion)
    assert not matches(spec, "MOBIUS", [service], 0xFFFF, radion)
    assert matches(spec, "MOBIUS", [service], 0x0202, radion)
    assert matches(spec, "", [], 0x0202, radion)
    # Another Rigado-module product: right company ID, unrelated payload.
    assert not matches(spec, "", [], 0x0202)
    assert not matches(spec, "", [], 0x0202, bytes.fromhex("0102030405"))


def test_loy_advertisement_selects_only_loypro():
    matched = [
        stem
        for stem, spec in specs().items()
        if matches(spec, "LOY0000000000", [FFF0])
    ]
    assert matched == ["loypro-led-display"]


def test_a170_pill_box_is_not_an_inkbird_or_an_iledcolor_panel():
    matched = [stem for stem, spec in specs().items() if matches(spec, "A170", [AF30, FF00])]
    assert matched == ["quin-pillcalendar"]


def test_iledcolor_panel_needs_name_and_af30_or_its_payload():
    spec = specs()["iledcolor-led-panel"]
    captured = bytes.fromhex("424402004000200300000d003d0044000000")
    assert matches(spec, "iledcolor-EA44", [AF30])
    assert not matches(spec, "iledcolor-EA44", [])
    assert not matches(spec, "renamed", [AF30])
    assert matches(spec, "renamed", [AF30], 0x5401, captured)
    assert matches(spec, "renamed", [], 0x5401, bytes.fromhex("590001"))
    assert not matches(spec, "renamed", [AF30], 0x5401, bytes.fromhex("0102"))


def test_inkbird_generations_are_told_apart_by_name_and_service():
    spec = specs()["inkbird-bbq-thermometer"]
    for name in ("BG-BT1X", "BBQ-4BW", "IBT-6X", "IBT-4WB", "Inkbird@IBT-2X-B"):
        assert matches(spec, name, [FF00])
        assert not matches(spec, name, [FFF0])
        # The short list alone must find every model, not just the full scan rule.
        prefixes = spec["device"]["identification"]["local_name_prefixes"]
        assert name.startswith(tuple(prefixes))
    assert not matches(spec, "", [FF00])


def test_every_documented_cat_printer_still_matches():
    spec = specs()["cat-printer"]
    for variant in spec["device"]["variants"]:
        name = (variant.get("identification") or {}).get("local_name_prefix")
        assert name, variant["model"]
        assert matches(spec, name, ["0000ae30-0000-1000-8000-00805f9b34fb"]), name
        assert matches(spec, name, [AF30]), name
    assert not matches(spec, "A170", [AF30])


def test_loypro_keeps_fff0_as_gatt_not_identity():
    spec = specs()["loypro-led-display"]
    assert spec["device"]["integration"] == "supported"
    assert spec["services"][0]["uuid"] == FFF0
    assert spec["device"]["testing"]["status"] == "verified"
    assert spec["device"]["testing"]["detail"] == "minimally-verified"

    observed = spec["protocol_details"]["read_only_identification"]["observed_reply"]
    assert (observed["width"], observed["height"]) == (48, 16)
    assert observed["width_height_endian"] == "little"
    assert "car_linkage" in observed["capabilities"]
    assert "brake" in observed["capabilities"]
    assert "accelerometer" not in observed["note"].lower()


def test_coolledx_matches_only_the_exact_basic_generation():
    spec = specs()["coolledx-led-sign"]
    identity = spec["device"]["identification"]
    assert identity["local_names"] == ["CoolLEDX"]
    assert "local_name_prefix" not in identity
    assert matches(spec, "CoolLEDX", [FFF0])
    for name in ("CoolLEDM", "CoolLEDU", "CoolLEDMX", "CoolLEDUX", "CoolLEDX2"):
        assert not matches(spec, name, [FFF0]), name


def test_treadmills_do_not_claim_generic_ftms():
    ftms = "00001826-0000-1000-8000-00805f9b34fb"
    urevo = specs()["urevo-walking-pad"]
    assert urevo["device"]["identification"]["local_name_prefixes"] == [
        "URTM",
        "SYWP",
    ]
    assert "service_uuids" not in urevo["device"]["identification"]
    assert matches(urevo, "URTM012", [ftms])
    assert matches(urevo, "SYWP006", [])
    assert not matches(urevo, "Generic treadmill", [ftms])

    kingsmith = specs()["kingsmith-walkingpad"]
    assert ftms not in kingsmith["device"]["identification"]["service_uuids"]
    assert not matches(kingsmith, "Generic treadmill", [ftms])
    for name in (
        "KS-MC21-abc",
        "KS-SMC21C-abc",
        "ZP-ZEALR1-abc",
        "KS-HD-Z1D",
        "KS-AP-RF3",
        "KS-AP-RP3",
        "KS-AP-ZP3",
    ):
        assert matches(kingsmith, name, [ftms]), name
    assert not matches(kingsmith, "KS-AP-unknown", [ftms])


def test_magic_display_requires_its_manufacturer_product_prefix():
    spec = specs()["magic-display"]
    identity = spec["device"]["identification"]
    assert "service_uuids" not in identity
    assert identity["manufacturer_data"]["company_id"] == 21076
    matcher = spec["device"]["discovery"]["methods"][0]["ble"]
    assert "service_uuids" not in matcher
    assert matcher["manufacturer_data"]["pattern"] == "0027"
    assert not matches(spec, "", ["0000fee9-0000-1000-8000-00805f9b34fb"])


def test_obd_hm10_uart_is_post_connect_routing_not_identity():
    spec = specs()["obd2-bluetooth-adapter"]
    ffe0 = "0000ffe0-0000-1000-8000-00805f9b34fb"
    assert spec["device"]["identification"]["service_uuids"] == [
        "000018f0-0000-1000-8000-00805f9b34fb"
    ]
    ble = spec["device"]["discovery"]["methods"][0]["ble"]
    assert ffe0 not in ble["service_uuids"]
    assert not matches(spec, "HM-10", [ffe0])
    assert matches(spec, "OBDII", [ffe0])


def test_ninebot_z_nus_fingerprint_never_activates_scooter_spec():
    nus = "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
    scooter = specs()["ninebot-segway-ble"]
    assert "service_uuids" not in scooter["device"]["identification"]
    assert "methods" not in scooter["device"]["discovery"]
    assert "manual selection" in scooter["device"]["discovery"]["none"].lower()
    assert not matches(scooter, "", [nus])
    assert not matches(scooter, "Ninebot Z", [nus])

    wheel = specs()["euc-wheellog-ble"]
    transport = wheel["protocol_details"]["euc_frame_formats"]["ninebot_z"][
        "transport"
    ]
    assert transport["verification"] == "reported"
    assert transport["service_uuid"] == nus
    assert transport["write_characteristic_uuid"] == (
        "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
    )
    assert transport["notify_characteristic_uuid"] == (
        "6e400003-b5a3-f393-e0a9-e50e24dcca9e"
    )
    assert transport["advertisement_identity"] is False
    assert "service_uuids" not in wheel["device"]["identification"]
    assert "methods" not in wheel["device"]["discovery"]
    assert not matches(wheel, "Ninebot Z", [nus])


NUS = "6e400001-b5a3-f393-e0a9-e50e24dcca9e"


def test_nus_is_never_an_identity_signal():
    offenders = []
    paths = list((ROOT / "device-specs" / "devices").glob("*.yaml"))
    paths += list((ROOT / "device-specs" / "examples").glob("*.yaml"))
    for path in paths:
        device = load_yaml(path)["device"]
        identities = [device.get("identification") or {}]
        identities += [
            variant.get("identification") or {}
            for variant in device.get("variants") or []
        ]
        if any(NUS in (identity.get("service_uuids") or []) for identity in identities):
            offenders.append(f"{path.stem}: identification")
        for index, method in enumerate(device.get("discovery", {}).get("methods") or []):
            if method.get("type") != "ble_scan":
                continue
            if NUS in ((method.get("ble") or {}).get("service_uuids") or []):
                offenders.append(f"{path.stem}: discovery.methods[{index}]")
    assert not offenders, (
        "Nordic UART is shared with the Ninebot Z and many incompatible "
        "protocols. Keep it in services as transport only; require manual "
        "selection or a discriminating name plus read-only confirmation: "
        + ", ".join(offenders)
    )


def test_ninebot_z_nus_observation_activates_no_incompatible_spec():
    for advertised_name in ("Ninebot Z", "Ninebot Z10", ""):
        activated = [
            stem
            for stem, spec in specs().items()
            if matches(spec, advertised_name, [NUS])
        ]
        assert activated == [], (
            f"Z observation {advertised_name!r} plus NUS activated: {activated}"
        )


def test_fixd_profiles_cannot_resolve_to_generic_obd_control_surface():
    note = (ROOT / "research-notes" / "fixd-obd-adapter.md").read_text(
        encoding="utf-8"
    )
    assert "IDENTIFICATION-ONLY RESEARCH" in note
    # Seven profiles under neutral labels: six BLE rows and the legacy one.
    rows = re.findall(r"^\| ([A-G]) \| ([^|]+?) \| BLE FFF0/FFF1/FFF2 \|$", note, re.M)
    assert [label for label, _ in rows] == list("ABCDEF")
    assert {name for _, name in rows} == {"FIXD2", "FIXD", "Appraisal PRO", "Auto Assist"}
    assert "Profile G" in note
    # The app's internal profile constants (SCREAMING_SNAKE identifiers) are
    # vendor-app internals and must not come back as backticked labels.
    internal = [
        token
        for token in re.findall(r"`([^`]+)`", note)
        if re.fullmatch(r"[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)*", token)
        and token not in {"OBDII"}
    ]
    assert internal == []

    # No executable spec may resolve a FIXD profile. Consequently none can
    # inherit generic ATI setup, ATZ/ATD reset, FFF2 commands or OBD requests.
    surfaces = [
        stem
        for stem, spec in specs().items()
        if (spec.get("protocol_details") or {}).get("fixd_profiles")
    ]
    assert surfaces == []

    obd_path = ROOT / "device-specs" / "devices" / "obd2-bluetooth-adapter.yaml"
    assert "FIXD" not in obd_path.read_text(encoding="utf-8")
    generic = specs()["obd2-bluetooth-adapter"]
    for name in ("FIXD", "FIXD2", "Appraisal PRO", "Auto Assist"):
        assert not matches(generic, name, [])
        assert not matches(generic, name, [FFF0])

    # Removing FIXD does not remove the existing generic family's own surface.
    fff2 = generic["services"][0]["characteristics"][1]
    assert fff2["uuid"] == "0000fff2-0000-1000-8000-00805f9b34fb"
    assert {"reset", "identify"} <= set(fff2["commands"])
    assert generic["device"]["setup"]["methods"]
    assert generic["obd"]["requests"]


def test_thermopro_uses_the_scan_configs_exact_names():
    spec = specs()["thermopro-tempspike-bbq"]
    identity = spec["device"]["identification"]
    assert "local_name_prefixes" not in identity
    for name in ("Thermopro", "TP960R", "TP971S", "I61W", "TP980R", "P925"):
        assert name in identity["local_names"]
        assert matches(spec, name, [])
    for name in ("TP999", "TP25-extra", "TempPro", "iBBQ"):
        assert not matches(spec, name, []), name


def test_no_spec_claims_a_device_by_a_shared_signal_alone():
    """Generic FTMS, a bare Apple company ID and a three-letter word are not identity.

    Each of these reached main in a new spec: a rower that listed 0x1826 as a
    scan axis (and so claimed every treadmill and bike in range), and a
    battery monitor whose scan matcher was company ID 0x004c with no payload
    pattern (every iBeacon and Apple device).
    """
    ftms = "00001826-0000-1000-8000-00805f9b34fb"
    claimed = sorted(
        stem for stem, spec in specs().items() if matches(spec, "Generic treadmill", [ftms])
    )
    assert claimed == [], f"specs identifying a device from generic FTMS alone: {claimed}"

    bare_apple = []
    for stem, spec in specs().items():
        discovery = spec["device"].get("discovery") or {}
        for method in discovery.get("methods") or []:
            block = (method.get("ble") or {}).get("manufacturer_data") or {}
            if block.get("company_id") == 76 and not block.get("pattern"):
                bare_apple.append(stem)
    assert bare_apple == [], (
        f"scan matchers on Apple's company ID with no payload pattern: {bare_apple}"
    )


def test_adaprox_never_auto_selects_another_tuya_product():
    spec = specs()["adaprox-fingerbot"]
    device = spec["device"]
    assert "methods" not in device["discovery"]
    assert "Manual selection is required" in device["discovery"]["none"]
    assert set(device["identification"]) == {"notes"}
    assert "manufacturer_data" not in device["identification"]
    assert "service_uuids" not in device["identification"]

    a201 = "0000a201-0000-1000-8000-00805f9b34fb"
    protocol3_service = "00001910-0000-1000-8000-00805f9b34fb"
    for advertised_name, advertised_services in (
        ("SGS01", [a201]),
        ("Tuya soil tester", []),
        ("Other Tuya product", [protocol3_service]),
        ("Fingerbot", [a201]),
    ):
        assert not matches(spec, advertised_name, advertised_services), (
            advertised_name,
            advertised_services,
        )


def test_soil_spec_never_auto_selects_generic_tuya_advertisements():
    spec = specs()["tuya-bt-soil-tester"]
    device = spec["device"]
    assert "methods" not in device["discovery"]
    assert "Manual selection is required" in device["discovery"]["none"]
    assert set(device["identification"]) == {"notes"}
    assert "manufacturer_data" not in device["identification"]
    assert "service_uuids" not in device["identification"]

    a201 = "0000a201-0000-1000-8000-00805f9b34fb"
    fd50 = "0000fd50-0000-1000-8000-00805f9b34fb"
    protocol3_service = "00001910-0000-1000-8000-00805f9b34fb"
    for advertised_name, advertised_services in (
        ("Generic Tuya", []),
        ("SGS01", [a201]),
        ("Tuya protocol 4", [fd50]),
        ("Other Tuya product", [protocol3_service]),
        ("Fingerbot", [a201, fd50]),
    ):
        assert not matches(spec, advertised_name, advertised_services), (
            advertised_name,
            advertised_services,
        )



def service_data_evidence(spec, records):
    """0 for nothing, 1 for a loose hit, 2 for a strict one."""
    best = 0
    for entry in (spec["device"].get("identification") or {}).get("service_data") or []:
        data = records.get(entry["uuid"])
        if data is None:
            continue
        if "pattern" not in entry:
            best = max(best, 1)
            continue
        pattern = bytes.fromhex(entry["pattern"])
        mask = bytes.fromhex(entry.get("mask", "ff" * len(pattern)))
        part = data[entry.get("offset", 0) :][: len(pattern)]
        if len(part) == len(pattern) and all(
            a & m == b & m for a, b, m in zip(part, pattern, mask, strict=True)
        ):
            best = 2
    return best


def test_service_data_entries_can_match_and_are_only_tie_breakers():
    found = 0
    for stem, spec in specs().items():
        entries = (spec["device"].get("identification") or {}).get("service_data") or []
        for entry in entries:
            found += 1
            if "mask" in entry:
                assert len(entry["mask"]) == len(entry["pattern"]), stem
                assert any(bytes.fromhex(entry["mask"])), stem
    assert found >= 17


def test_xiaomi_product_ids_separate_the_plant_sensor_from_the_scale():
    fe95 = "0000fe95-0000-1000-8000-00805f9b34fb"
    catalogue = specs()
    plant, scale = catalogue["xiaomi-miflora"], catalogue["xiaomi-mi-scale-s400"]
    for product, expected in (("9800", (2, 0)), ("d930", (0, 2)), ("5b05", (0, 0))):
        frame = {fe95: bytes.fromhex("7120" + product + "01")}
        assert (service_data_evidence(plant, frame), service_data_evidence(scale, frame)) == expected
    assert service_data_evidence(plant, {fe95: b"\x71\x20"}) == 0


def test_withings_model_is_read_whatever_the_protocol_version():
    fd77 = "0000fd77-0000-1000-8000-00805f9b34fb"
    spec = specs()["withings-body-smart-comp-ble"]
    assert service_data_evidence(spec, {fd77: bytes.fromhex("1012ff")}) == 2
    assert service_data_evidence(spec, {fd77: bytes.fromhex("2012ff")}) == 2
    assert service_data_evidence(spec, {fd77: bytes.fromhex("1010ff")}) == 0


def test_advisory_names_exist_and_are_never_required():
    advisory = set()
    for stem, spec in specs().items():
        device = spec["device"]
        identity = device.get("identification") or {}
        if not identity.get("local_name_advisory"):
            continue
        advisory.add(stem)
        assert not identity.get("require_name_and_service"), stem
        methods = device.get("discovery", {}).get("methods") or []
        assert {"local_name_prefix", "local_name_prefixes", "local_names"} & set(identity) or any(
            (m.get("ble") or {}).get("local_name") for m in methods
        ), stem
    assert {"anova-precision-cooker", "petronics-mousr", "marshall-bluetooth"} <= advisory


def test_atc_thermometer_is_known_by_the_address_in_its_own_payload():
    uuid = "0000181a-0000-1000-8000-00805f9b34fb"
    spec = specs()["xiaomi-lywsd03mmc"]
    # Made-up units: only the A4:C1:38 prefix is real.
    atc1441 = bytes.fromhex("a4c138000001" + "00d7" + "2d" + "50" + "0b80" + "01")
    pvvx = bytes.fromhex("01000038c1a4" + "6608" + "9411" + "800b" + "50" + "01" + "00")
    other = bytes.fromhex("0102030405060708090a")
    assert service_data_evidence(spec, {uuid: atc1441}) == 2
    assert service_data_evidence(spec, {uuid: pvvx}) == 2
    assert service_data_evidence(spec, {uuid: other}) == 1


def short(uuid16):
    return f"0000{uuid16}-0000-1000-8000-00805f9b34fb"


# Classic service classes, serial modules and SDK examples: no product's own.
# fcd2 is BTHome's: every BTHome sensor, whatever its brand, sends it.
GENERIC = {short(u) for u in ("00ff", "1000", "ffd5", "ffe0", "ffe5", "fcd2")}
# The spec that IS the shared protocol may still claim its own UUID.
GENERIC_OWNERS = {"bthome-v2": {short("fcd2")}}


def test_generic_services_never_identify_alone():
    offenders = []
    for stem, spec in specs().items():
        device = spec["device"]
        blocks = [device.get("identification") or {}]
        blocks += [
            m.get("ble") or {}
            for m in device.get("discovery", {}).get("methods") or []
            if m.get("type") == "ble_scan"
        ]
        generic = GENERIC - GENERIC_OWNERS.get(stem, set())
        if any(
            generic & set(b.get("service_uuids") or []) and not b.get("require_name_and_service")
            for b in blocks
        ):
            offenders.append(stem)
    assert not offenders, "Go by name, or set require_name_and_service: " + ", ".join(offenders)


def test_a_bthome_advertisement_is_not_a_b_parasite_or_an_atc_thermometer():
    bthome = [short("fcd2")]
    claimed = matching("SBHT-003C", bthome)
    assert "b-parasite-ble" not in claimed
    assert "xiaomi-lywsd03mmc" not in claimed
    assert "bthome-v2" in claimed
    assert "b-parasite-ble" in matching("prst", bthome)
    assert "xiaomi-lywsd03mmc" in matching("ATC_A1B2C3", bthome)


def matching(name, services=(), company=None):
    return {
        stem for stem, spec in specs().items() if matches(spec, name, list(services), company)
    }


def test_airpods_are_not_a_motorcycle_light():
    services = [short(u) for u in ("1000", "110b", "110c", "110e", "111e", "1200")]
    assert matching("AirPods Pro", services) == set()
    assert matching("Multi_LED") == {"proglow-motorcycle-led"}


def test_govee_thermometers_plugs_and_lights_are_kept_apart():
    for name in ("GVH5075_BBCC", "GVH5177_1234", "Govee_H5074_1234", "Govee_H5179_1234"):
        assert matching(name) == {"govee-h5075-thermo"}, name
    assert matching("GVH5086ABCD") == {"govee-h5080-plug"}
    assert "govee-rgbic-light" in matching("GVH6199ABCD")
    assert "govee-h5075-thermo" not in matching("GVH6199ABCD")


def test_an_h5075_is_known_by_its_beacon_and_other_beacons_are_not():
    """Its scan response is an iBeacon, under Apple's company ID and no name."""
    spec = specs()["govee-h5075-thermo"]
    beacon = bytes.fromhex("0215494e54454c4c495f524f434b535f48575075f2ffc2")
    assert matches(spec, "", [], 76, beacon)
    # Another iBeacon, another Govee major, an Apple record, no payload.
    assert not matches(spec, "", [], 76, bytes.fromhex("0215" + "11" * 16 + "50750001c5"))
    assert not matches(spec, "", [], 76, beacon.replace(b"\x50\x75", b"\x50\x74"))
    assert not matches(spec, "", [], 76, bytes.fromhex("1005031c"))
    assert not matches(spec, "", [], 76)


def test_names_that_replaced_a_generic_service_still_match():
    for name, stem in {
        "LEDGlowMoto": "seeblue-motorcycle-led",
        "SP105E": "sp105e-magic-led",
        "SP107E": "leds2rave4-lunchbox-led",
        "SP630E": "banlanx-sp6xxe",
        "Slacker_1234567890": "motool-slacker",
        "Triones~0001": "qh-happylighting-led-strips",
        "D11s_0001": "fichero-d11-printer",
        "SF-GGS-CB": "spider-farmer-ggs",
        "S202_abcdef": "ttlock-sciener-ble",
    }.items():
        assert matching(name) == {stem}, name
    assert "ttlock-sciener-ble" not in matching("S24 Ultra")
    badge = "bluetooth-led-name-badge"
    assert badge in matching("LSLED", [short("fee0")])
    assert badge not in matching("Amazfit Bip", [short("fee0")])


def test_hue_and_aranet_are_known():
    fe0f = short("fe0f")
    assert matching("Hue Lamp", [fe0f]) == {"philips-hue-bluetooth"}
    assert matching("Desk", [fe0f]) == {"philips-hue-bluetooth"}
    assert matching("Aranet4 00000") == {"aranet4"}
    assert matching("", [short("fce0")]) == {"aranet4"}


def test_bosch_glm_request_frames_carry_the_documented_checksum():
    """CRC-8, polynomial 0xA6, initial 0xAA, over every frame the spec states."""
    spec = specs()["bosch-glm-rangefinder"]

    def crc(data):
        value = 0xAA
        for byte in data:
            value ^= byte
            for _ in range(8):
                value = ((value << 1) ^ (0xA6 if value & 0x80 else 0)) & 0xFF
        return value

    char = spec["services"][0]["characteristics"][0]
    details = spec["protocol_details"]
    frames = [bytes(char["commands"]["request_readings"]["value"])]
    frames += [bytes.fromhex(h) for h in details["classic_models"]["requests"].values()]
    frames += [bytes.fromhex(e["bytes"]) for e in details["request_frame"]["examples"]]
    assert len(frames) == 9
    for frame in frames:
        assert crc(frame[:-1]) == frame[-1], frame.hex(" ")


def test_the_h5108_example_decodes_as_stated():
    fmt = specs()["govee-h5075-thermo"]["payload_formats"]["H5108_Advertisement"]
    data = bytes.fromhex(fmt["example"])
    raw = int.from_bytes(data[2:5], "big")
    magnitude = (raw & 0x7FFFFF) // 1000 / 10
    assert (-magnitude if raw & 0x800000 else magnitude) == -18.0
    assert data[5] & 0x7F == 100


def test_banlanx_is_known_by_its_model_name_not_by_sp6():
    for name in ("SP601E", "SP621E", "SP630E", "SP63AE", "SP64AE"):
        assert "banlanx-sp6xxe" in matching(name), name
    for name in ("SP6", "SP6 Pro", "SP650", "SP6000-Speaker"):
        assert "banlanx-sp6xxe" not in matching(name), name
