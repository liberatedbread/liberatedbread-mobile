"""Both Sysgration tire sensor layouts."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/sysgration-ble-tpms.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_cap_frame():
    frame = example("CapFrame")
    assert int.from_bytes(frame[6:10], "little") == 230000
    assert int.from_bytes(frame[10:14], "little") == 2150
    assert frame[14] == 91


def test_beacon_reading():
    major_minor = example("BeaconReading")
    assert (major_minor[2] & 0x7F) - 40 == 25
    assert major_minor[3] * 2.5 == 230
