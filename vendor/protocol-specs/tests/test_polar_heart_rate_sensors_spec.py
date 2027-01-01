"""Decode the ECG example of the Polar stream frame."""

import pathlib

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/polar-heart-rate-sensors.yaml"
    ).read_text()
)


def test_ecg_frame():
    frame = bytes.fromhex(SPEC["payload_formats"]["StreamFrame"]["example"])
    assert frame[0] & 0x3F == 0
    assert int.from_bytes(frame[1:9], "little") == 1_000_000_000
    assert frame[9] == 0
    samples = [
        int.from_bytes(frame[i : i + 3], "little", signed=True) for i in range(10, len(frame), 3)
    ]
    assert samples == [10, -10]
