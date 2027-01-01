"""The packet header and message numbers of the Basis Peak."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/basis-peak.yaml").read_text(
        encoding="utf-8"
    )
)


def test_requests_split_into_header_and_message():
    commands = SPEC["services"][0]["characteristics"][0]["commands"]
    wanted = {"get_battery": (1, 0x12), "get_recording_info": (3, 0), "get_language": (4, 0x0E)}
    for name, (group, number) in wanted.items():
        packet = bytes(commands[name]["value"])
        assert packet[0] == 0x80
        assert packet[1] == number
        assert (packet[2] >> 3, packet[2] & 7) == (group, 0)
        assert int.from_bytes(packet[3:5], "little") == len(packet) - 5
