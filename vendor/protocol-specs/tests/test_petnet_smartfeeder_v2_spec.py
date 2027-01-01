"""Decode the example Wi-Fi record of the Petnet feeder."""

import base64
import pathlib

import yaml

SPEC = yaml.safe_load(
    (
        pathlib.Path(__file__).parents[1] / "device-specs/devices/petnet-smartfeeder-v2.yaml"
    ).read_text()
)


def test_wifi_record():
    record = bytes.fromhex(SPEC["payload_formats"]["WifiRecord"]["example"])
    assert (record[0], record[-1]) == (0x02, 0x04)
    fields = [base64.b64decode(part) for part in record[1:-1].split(b"\x1e")]
    assert fields == [b"home", b"pass", b"tok"]
