"""Check the EL-BT-2 settings layout, scaling and checksum against the spec's vectors."""

import binascii
import pathlib

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/lascar-el-bt-2.yaml").read_text()
)
DOWNLOAD = SPEC["protocol_details"]["download"]


def test_settings_layout_has_no_gap_and_fills_the_answer():
    response = SPEC["commands"]["read_config"]["response"]
    end = 0
    for field in response["format"]:
        assert field["offset"] == end, field["name"]
        end += field["length"]
    assert end == response["length"]


def test_checksum_and_reading_vectors():
    check = DOWNLOAD["checksum"]["check"]
    crc = binascii.crc_hqx(check["input_ascii"].encode(), 0xFFFF)
    assert crc.to_bytes(4, "big") == bytes.fromhex(check["bytes_to_send"])

    raw = bytes.fromhex(DOWNLOAD["test_vector"]["reading"])
    values = [
        int.from_bytes(raw[f["offset"] : f["offset"] + f["length"]], "big", signed=True) * f["scale"]
        + f.get("value_offset", 0)
        for f in SPEC["commands"]["read_current"]["response"]["format"]
    ]
    decoded = DOWNLOAD["test_vector"]["decoded"]
    assert [round(v, 2) for v in values] == [decoded["temperature_c"], decoded["humidity"]]
