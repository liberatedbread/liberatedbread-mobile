#!/usr/bin/env python3
"""Independent HYDRAO shower-head decoder checks, standard library only.

The codec below is transcribed from the field layouts in the YAML; it imports
none of the community clients. Vectors are public gatttool reads (reported) or
synthetic values built from the hardware-tested scales (hypothesis).
"""

from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/hydrao-smart-shower.yaml").read_text()
)
DETAILS = SPEC["protocol_details"]
VECTORS = DETAILS["test_vectors"]
SERVICE = next(s for s in SPEC["services"] if s["uuid"].startswith("0000180f"))
CHARS = {c["uuid"]: c for c in SERVICE["characteristics"]}

VOLUMES = "0000ca1c-0000-1000-8000-00805f9b34fb"
TEMPERATURE = "0000ca32-0000-1000-8000-00805f9b34fb"
DURATION = "0000ca26-0000-1000-8000-00805f9b34fb"
THRESHOLDS = "0000ca1d-0000-1000-8000-00805f9b34fb"
FIRMWARE = "00002a26-0000-1000-8000-00805f9b34fb"
HARDWARE = "0000ca24-0000-1000-8000-00805f9b34fb"
DEVICE_ID = "0000ca28-0000-1000-8000-00805f9b34fb"


def u16le(data, offset):
    if len(data) < offset + 2:
        raise ValueError("truncated")
    return data[offset] | data[offset + 1] << 8


def decode_volumes(data):
    if len(data) < 4:
        raise ValueError("truncated")
    return {"rolling_total_volume_l": u16le(data, 0), "current_volume_l": u16le(data, 2)}


def decode_temperature(data):
    if len(data) < 4:
        raise ValueError("truncated")
    return {
        "current_temperature_c": u16le(data, 0) / 2,
        "average_temperature_c": u16le(data, 2) / 2,
    }


def decode_duration(data):
    return {"shower_duration_s": u16le(data, 0) / 50}


def decode_thresholds(data):
    if len(data) != 16:
        raise ValueError("threshold value must be 16 bytes")
    return {
        "thresholds": [
            {"volume_l": data[i], "rgb": data[i + 1 : i + 4].hex()} for i in range(0, 16, 4)
        ]
    }


def encode_thresholds(entries):
    out = bytearray()
    for entry in entries:
        out.append(entry["volume_l"])
        out += bytes.fromhex(entry["rgb"])
    if len(out) != 16:
        raise ValueError("exactly four entries are required")
    return bytes(out)


def set_threshold(current, entry, volume_l=None, rgb=None):
    """Read-modify-write: change one entry, keep the other twelve bytes."""
    table = decode_thresholds(current)["thresholds"]
    if volume_l is not None:
        table[entry - 1]["volume_l"] = volume_l
    if rgb is not None:
        table[entry - 1]["rgb"] = rgb
    return encode_thresholds(table)


def decode_device_id(data):
    if len(data) != 12:
        raise ValueError("device id must be 12 bytes")
    return {"device_id": "-".join(data[i : i + 4][::-1].hex() for i in range(0, 12, 4))}


DECODERS = {
    VOLUMES: decode_volumes,
    TEMPERATURE: decode_temperature,
    DURATION: decode_duration,
    THRESHOLDS: decode_thresholds,
    FIRMWARE: lambda d: {"firmware_revision": d.decode("ascii")},
    HARDWARE: lambda d: {"hardware_version": u16le(d, 0)},
    DEVICE_ID: decode_device_id,
}

DECODE_VECTORS = [v for v in VECTORS if "hex" in v]


@pytest.mark.parametrize("vector", DECODE_VECTORS, ids=lambda v: v["name"])
def test_vectors_decode(vector):
    decoded = DECODERS[vector["characteristic"]](bytes.fromhex(vector["hex"]))
    for key, expected in vector["expected"].items():
        if isinstance(expected, float):
            assert decoded[key] == pytest.approx(expected), key
        else:
            assert decoded[key] == expected, key


def test_threshold_read_modify_write_vector():
    vector = next(v for v in VECTORS if v["name"] == "thresholds_set_first_volume_to_10")
    base = bytes.fromhex(vector["base_hex"])
    change = vector["change"]
    written = set_threshold(base, change["entry"], volume_l=change["volume_l"])
    assert written.hex() == vector["expected_write_hex"]
    assert written[4:] == base[4:]


def test_threshold_roundtrip_and_colour_change():
    base = bytes.fromhex(next(v for v in VECTORS if v["name"] == "thresholds_public_gatttool")["hex"])
    assert encode_thresholds(decode_thresholds(base)["thresholds"]) == base
    changed = set_threshold(base, 4, rgb="ffa500")
    assert changed[:13] == base[:13]
    assert changed[13:] == bytes.fromhex("ffa500")


def test_threshold_command_template_renders_the_same_bytes():
    command = CHARS[THRESHOLDS]["commands"]["set_led_thresholds"]
    table = decode_thresholds(
        bytes.fromhex(next(v for v in VECTORS if v["name"] == "thresholds_public_gatttool")["hex"])
    )["thresholds"]
    params = {}
    for n, entry in enumerate(table, start=1):
        rgb = bytes.fromhex(entry["rgb"])
        params.update({f"volume_{n}": entry["volume_l"], f"red_{n}": rgb[0], f"green_{n}": rgb[1], f"blue_{n}": rgb[2]})
    rendered = bytes(params[slot.strip("{}")] for slot in command["template"])
    assert rendered == encode_thresholds(table)
    assert set(command["parameters"]) == set(params)
    assert len(command["template"]) == 16


def test_volume_high_byte_is_not_dropped():
    """A low-byte-only decode (seen in one public client) gives 217 here."""
    assert decode_volumes(bytes.fromhex("d9030300"))["rolling_total_volume_l"] == 985


@pytest.mark.parametrize("length", range(4))
def test_truncated_two_field_reads_are_rejected(length):
    for decoder in (decode_volumes, decode_temperature):
        with pytest.raises(ValueError):
            decoder(bytes(length))


def test_format_blocks_match_the_codec():
    """The YAML's declared offsets and scales are what the codec uses."""
    by_name = {
        f["name"]: f
        for uuid in (VOLUMES, TEMPERATURE, DURATION)
        for f in CHARS[uuid]["format"]
    }
    assert by_name["rolling_total_volume"]["offset"] == 0
    assert by_name["current_volume"]["offset"] == 2
    assert by_name["current_temperature"]["scale"] == 0.5
    assert by_name["average_temperature"]["offset"] == 2
    assert by_name["shower_duration"]["scale"] == pytest.approx(1 / 50)
    for field in by_name.values():
        assert field["type"] == "uint16" and field["endianness"] == "little"
    threshold_fields = CHARS[THRESHOLDS]["format"]
    assert [f["offset"] for f in threshold_fields] == list(range(16))


def test_entities_bind_declared_fields():
    for entity in SPEC["entities"]:
        fields = {f["name"] for f in CHARS[entity["state_characteristic"]]["format"]}
        assert entity["state_mapping"]["value"] in fields


def _sig_assigned_short_uuids():
    tsv = Path(__file__).parents[1] / "registries/bluetooth-service-uuids.tsv"
    return {
        line.split("\t")[0].lower()
        for line in tsv.read_text().splitlines()
        if line.strip() and not line.startswith("#")
    }


def test_identification_carries_no_sig_assigned_uuid():
    # The vendor reused 0x180f for its own data service. Listed as an
    # identification UUID it would admit every device advertising the SIG
    # Battery Service, and stop clients decoding real battery services.
    sig = _sig_assigned_short_uuids()
    assert "180f" in sig
    base = "-0000-1000-8000-00805f9b34fb"
    identification = SPEC["device"]["identification"]
    for uuid in identification.get("service_uuids", []):
        uuid = uuid.lower()
        short = uuid[4:8] if uuid.startswith("0000") and uuid.endswith(base) else None
        assert short not in sig, uuid
    assert identification["local_name_prefix"] == "HYDRAO"
    # The data service itself stays declared under services.
    assert SERVICE["uuid"] == "0000180f" + base


def test_honesty_markers():
    assert SPEC["device"]["testing"]["status"] == "untested"
    assert CHARS[THRESHOLDS]["commands"]["set_led_thresholds"]["verification"] == "hypothesis"
    assert {v["verification"] for v in VECTORS} <= {"reported", "hypothesis"}
    # Unknown-payload writes stay command-free so nothing can send them.
    for uuid in ("0000ca1e", "0000ca1f", "0000ca20", "0000ca25", "0000ca30", "0000ca22"):
        char = next(c for u, c in CHARS.items() if u.startswith(uuid))
        assert "commands" not in char, uuid
    assert any("History" in u for u in SPEC["remaining_unknowns"])
