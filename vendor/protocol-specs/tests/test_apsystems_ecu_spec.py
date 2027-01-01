"""The APsystems ECU frame rule, and the records its examples carry."""

import struct
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/apsystems-ecu.yaml").read_text()
)


def _check_length(frame: bytes) -> None:
    assert frame.startswith(b"APS11") and frame.endswith(b"END\n")
    assert int(frame[5:9]) == len(frame) - 1


def test_every_frame_states_its_own_length():
    for command in SPEC["commands"].values():
        body = command.get("example_body", command.get("body", ""))
        if body.startswith("APS"):
            _check_length(body.encode())
    for reply in SPEC["payload_formats"].values():
        _check_length(bytes.fromhex(reply["example"]))


def test_inverter_records_walk_to_the_trailer():
    types = SPEC["protocol_details"]["inverter_records"]["types"]
    frame = bytes.fromhex(SPEC["payload_formats"]["InverterReply"]["example"])
    count = struct.unpack_from(">H", frame, 17)[0]
    at, seen = 26, []
    for _ in range(count):
        kind = frame[at + 7 : at + 9].decode()
        frequency, temperature, power = struct.unpack_from(">3H", frame, at + 9)
        seen.append((frame[at : at + 6].hex(), frequency / 10, temperature - 100, power))
        at += types[kind]["length"]
    assert frame[at:] == b"END\n"
    assert seen == [("400000000001", 50.0, 35, 200), ("800000000002", 49.9, 40, 201)]
