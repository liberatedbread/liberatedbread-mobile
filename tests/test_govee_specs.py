"""Govee specs: names reach the right spec, readings decode, frames add up."""

import copy
import re
from functools import lru_cache, reduce
from operator import xor
from pathlib import Path

import pytest
import yaml
from test_ble_identity_matching import matches

ROOT = Path(__file__).resolve().parents[1]
THERMO, PLUG, BULB, BACKLIGHT, RGB, RGBIC = STEMS = (
    "govee-h5075-thermo",
    "govee-h5080-plug",
    "govee-h6001-bulb",
    "govee-h6101-backlight",
    "govee-rgb-light",
    "govee-rgbic-light",
)
LIGHTS = {RGB, RGBIC}


@lru_cache(maxsize=1)
def specs():
    return {
        stem: yaml.safe_load(
            (ROOT / "device-specs" / "devices" / f"{stem}.yaml").read_text(encoding="utf-8")
        )
        for stem in STEMS
    }


def claimed(name):
    return {stem for stem, spec in specs().items() if matches(spec, name, [])}


def variant_prefixes(variant):
    identity = variant["identification"]
    return identity.get("local_name_prefixes") or [identity["local_name_prefix"]]


def commands(spec):
    return {
        name: command
        for service in spec["services"]
        for characteristic in service.get("characteristics") or []
        for name, command in (characteristic.get("commands") or {}).items()
    }


@pytest.mark.parametrize("stem", STEMS)
def test_every_listed_model_can_be_found(stem):
    for variant in specs()[stem]["device"].get("variants") or []:
        for prefix in variant_prefixes(variant):
            assert stem in claimed(f"{prefix}_BBCC"), prefix


def test_thermometers_are_found_by_either_block_alone():
    spec = specs()[THERMO]
    by_prefix, by_regex = copy.deepcopy(spec), copy.deepcopy(spec)
    del by_prefix["device"]["discovery"]
    del by_regex["device"]["identification"]
    for variant in spec["device"]["variants"]:
        for prefix in variant_prefixes(variant):
            assert matches(by_prefix, f"{prefix}_BBCC", []), prefix
            assert matches(by_regex, f"{prefix}_BBCC", []), prefix
            assert claimed(f"{prefix}_BBCC") == {THERMO}, prefix


@pytest.mark.parametrize(
    "name",
    ["GVH5055", "GVH5106", "GV5121", "GV5122", "GV5125", "GVH5151", "GVH5160", "GVH5161",
     "GVH5181", "GVH5182", "GVH5183", "GVH5184", "GVH5198", "ihoment_H5080", "ihoment_H5082"],
)
def test_other_h5xxx_products_are_not_thermometers(name):
    assert THERMO not in claimed(f"{name}_BBCC")


def test_lights_leave_the_bulb_and_backlights_to_their_own_specs():
    for brand in ("ihoment", "Govee", "Minger"):
        assert claimed(f"{brand}_H6001_BBCC") == {BULB}
        assert claimed(f"{brand}_H6101_BBCC") == {BACKLIGHT}
        assert claimed(f"{brand}_H6104_BBCC") == {BACKLIGHT}
        # The neighbours on every side of the gaps are still lights.
        for sku in ("H6000", "H6002", "H600A", "H6005", "H6010", "H6076", "H6099", "H60A0",
                    "H6100", "H6102", "H6103", "H6105", "H610A", "H6110", "H6159", "H61A0",
                    "H6601", "H7040"):
            assert claimed(f"{brand}_{sku}_BBCC") == LIGHTS, (brand, sku)


def packed(raw, rule):
    value = int.from_bytes(raw, rule["endianness"])
    magnitude = value & rule["magnitude_mask"]
    temperature = magnitude // rule["temperature"]["floor_divide"] * rule["temperature"]["scale"]
    if value & rule["sign_mask"]:
        temperature = -temperature
    return temperature, magnitude % rule["humidity"]["modulo"] * rule["humidity"]["scale"]


def decode(layout, payload, encodings):
    assert len(payload) in layout["lengths"]
    if "packed_offset" in layout:
        start = layout["packed_offset"]
        temperature, humidity = packed(payload[start : start + 3], encodings["packed_decimal"])
    else:
        temperature, humidity = (
            int.from_bytes(
                payload[f["offset"] : f["offset"] + 2], f["endianness"], signed=f["type"] == "int16"
            )
            * f["scale"]
            for f in (layout["temperature"], layout["humidity"])
        )
    battery = payload[layout["battery_offset"]] & encodings["battery_byte"]["mask"]
    return temperature, humidity, battery


def test_each_advertisement_example_decodes_as_stated():
    block = specs()[THERMO]["protocol_details"]["advertisement_layouts"]
    for layout in block["layouts"]:
        example = layout["example"]
        payload = bytes.fromhex(example["payload"])
        temperature, humidity, battery = decode(layout, payload, block["encodings"])
        assert temperature == pytest.approx(example["temperature_c"]), layout["id"]
        assert battery == example["battery_percent"], layout["id"]
        if layout.get("humidity") is False:
            assert "humidity_percent" not in example
        else:
            assert humidity == pytest.approx(example["humidity_percent"]), layout["id"]
        for key in ("probe", "sensor"):
            if key in layout:
                assert layout[key]["values"][payload[layout[key]["offset"]]] == example[key]


def test_packed_temperature_can_be_negative():
    rule = specs()[THERMO]["protocol_details"]["advertisement_layouts"]["encodings"]
    raw = (0x800000 | 106423).to_bytes(3, "big")
    assert packed(raw, rule["packed_decimal"]) == pytest.approx((-10.6, 42.3))


def test_every_thermometer_has_an_advertisement_layout():
    spec = specs()[THERMO]
    models = {v["model"] for v in spec["device"]["variants"]}
    layouts = spec["protocol_details"]["advertisement_layouts"]["layouts"]
    assert {m for layout in layouts for m in layout["models"]} == models
    # Only the H5075 was in the room.
    assert [x["models"] for x in layouts if x["verification"] == "confirmed"] == [["H5075"]]


def test_a_connected_h5075_can_show_temperature_and_humidity():
    spec = specs()[THERMO]
    service = spec["services"][0]
    characteristic = service["characteristics"][0]
    reply = bytes.fromhex("aa0a8209870e") + bytes(13)
    reply += bytes([reduce(xor, reply)])
    match = characteristic["format_match"]
    assert reply[match["offset"]] == match["value"]
    assert bytes.fromhex("aa08")[match["offset"]] != match["value"]
    fields = {f["name"]: f for f in characteristic["format"]}
    assert sum(f["length"] for f in fields.values()) == len(reply)

    expected = {"Temperature": 24.34, "Humidity": 37.19}
    for name, value in expected.items():
        # One entity per name: an unbound twin for the other models would put
        # "not available" beside a reading that is on screen.
        [bound] = [e for e in spec["entities"] if e["name"] == name]
        assert bound["variants"] == ["H5075"]
        assert bound["state_characteristic"] == characteristic["uuid"]
        assert bound["state_command"] in characteristic["commands"]
        field = fields[bound["state_mapping"]["value"]]
        raw = int.from_bytes(
            reply[field["offset"] : field["offset"] + field["length"]],
            field["endianness"],
            signed=field["type"].startswith("int"),
        )
        assert raw * field["scale"] == pytest.approx(value)

    # The first command after connecting is usually lost, so one is spent.
    subscribe, warm_up = service["initialization"]
    assert subscribe["subscribe"] is True
    assert warm_up["write"] == characteristic["commands"]["get_current_measurement"]["value"]


@pytest.mark.parametrize("stem", STEMS)
def test_fixed_frames_are_twenty_bytes_with_a_true_checksum(stem):
    # Firmware-update writes share the services but not the framing.
    frames = {
        n: c["value"]
        for n, c in commands(specs()[stem]).items()
        if "value" in c and "ota" not in n
    }
    assert frames
    for name, frame in frames.items():
        assert len(frame) == 20, name
        assert reduce(xor, frame[:-1]) == frame[-1], name


@pytest.mark.parametrize("stem", STEMS)
def test_entities_name_real_commands(stem):
    spec = specs()[stem]
    known = commands(spec)
    models = {v["model"] for v in spec["device"].get("variants") or []}
    for entity in spec["entities"]:
        assert set(entity.get("variants") or []) <= models
        for command in (entity.get("commands") or {}).values():
            assert command in known, (entity["name"], command)


def test_each_plug_model_gets_its_own_on_off_bytes():
    spec = specs()[PLUG]
    known = commands(spec)
    sent = {
        (model, entity["name"]): tuple(
            known[entity["commands"][key]]["value"][2] for key in ("turn_on", "turn_off")
        )
        for entity in spec["entities"]
        for model in entity["variants"]
    }
    assert sent == {
        ("H5080", "Plug Outlet"): (0xFF, 0xF0),
        ("H5082", "Left Outlet"): (0x22, 0x20),
        ("H5082", "Right Outlet"): (0x11, 0x10),
        ("H5086", "Metering Plug Outlet"): (0x01, 0x00),
    }
    # AA 07 needs its sub-code.
    assert known["get_hardware_version"]["value"][:3] == [0xAA, 0x07, 0x03]


def test_brightness_scale_follows_the_model():
    def span(stem, command):
        parameter = commands(specs()[stem])[command]["parameters"]["brightness"]
        return parameter["min"], parameter["max"]

    assert span(BACKLIGHT, "set_brightness") == (20, 254)
    for stem in (RGB, RGBIC):
        assert span(stem, "set_brightness") == (0, 100)
        assert span(stem, "set_brightness_raw") == (20, 254)

    spec = specs()[RGB]
    scale = spec["protocol_details"]["brightness_scale"]
    older, newer = (
        next(e["variants"] for e in spec["entities"] if e["commands"]["set_brightness"] == command)
        for command in ("set_brightness_raw", "set_brightness")
    )
    assert older == scale["raw_models"]
    assert set(scale["either_by_hardware_version"]) <= set(newer)
    # Every model gets exactly one light.
    assert sorted(older + newer) == sorted(v["model"] for v in spec["device"]["variants"])


def test_the_thermometer_guide_counts_the_models_right():
    guide = (ROOT / "docs/devices/govee-h5075-thermo.md").read_text(encoding="utf-8")
    siblings = len(specs()[THERMO]["device"]["variants"]) - 1
    assert int(re.search(r"\+ (\d+) untested", guide)[1]) == siblings
