"""Check the Escea frame checksum against the spec's own frames."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/escea-fireplace.yaml").read_text()
)


def assert_frame(frame: bytes) -> None:
    assert len(frame) == 15
    assert (frame[0], frame[14]) == (0x47, 0x46)
    assert frame[13] == sum(frame[1:13]) % 256


def test_every_frame_passes_the_checksum():
    for vector in SPEC["protocol_details"]["test_vectors"]:
        assert_frame(bytes.fromhex(vector["hex"]))
    for command in SPEC["commands"].values():
        if all(isinstance(byte, int) for byte in command["template"]):
            assert_frame(bytes(command["template"]))
    assert_frame(bytes.fromhex(SPEC["commands"]["set_temperature"]["example_body"]))


def test_status_reply_fields():
    reply = bytes.fromhex(SPEC["payload_formats"]["Status"]["example"])
    assert reply[1:3] == bytes([0x80, 6])
    assert list(reply[3:9]) == [0, 1, 0, 0, 27, 24]
