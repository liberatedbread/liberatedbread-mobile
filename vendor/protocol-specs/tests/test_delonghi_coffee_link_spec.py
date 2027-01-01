"""De'Longhi Coffee Link frames: length byte and CRC, checked on every command."""

import binascii
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/delonghi-coffee-link.yaml").read_text()
)
CHAR = SPEC["services"][0]["characteristics"][0]


def good(frame):
    crc = binascii.crc_hqx(frame[:-2], 0x1D0F).to_bytes(2, "big")
    return frame[1] == len(frame) - 1 and frame[-2:] == crc


def test_every_command_has_a_valid_length_and_crc():
    for name, command in CHAR["commands"].items():
        frame = bytes(command["value"])
        assert frame[0] == 0x0D and good(frame), name


def test_sample_replies_and_the_known_bad_one():
    samples = SPEC["protocol_details"]["sample_replies"]
    for name, text in samples.items():
        frame = bytes.fromhex(text)
        assert frame[0] == 0xD0 and len(frame) == 19 and good(frame), name
    fields = {f["name"]: f for f in CHAR["format"]}
    low = bytes.fromhex(samples["low_water"])
    assert low[fields["alarms"]["offset"]] & 1  # bit 0: tank empty
    assert low[fields["machine_state"]["offset"]] == 7


def test_published_constants():
    commands = CHAR["commands"]
    assert bytes(commands["read_status"]["value"]).hex() == "0d05750fda25"
    assert bytes(commands["brew_espresso"]["value"]).hex() == "0d1183f00101010028020308000000068ffc"
    assert bytes(commands["stop_steam"]["value"]).hex() == "0d0883f0110206de82"
