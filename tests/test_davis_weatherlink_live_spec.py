"""Rebuild the WeatherLink Live Bluetooth set-up packets from the rules in the spec."""

import pathlib
import struct

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/davis-weatherlink-live.yaml").read_text()
)
VECTORS = SPEC["protocol_details"]["ble_setup"]["test_vectors"]
TIME, DEVICE = 0x5F000000, 0x00700001


def message(kind, operation, body=b""):
    tail = bytes([operation]) + struct.pack("<II", TIME, DEVICE) + body
    return bytes([kind]) + struct.pack("<H", len(tail)) + tail


def setting(name, value):
    rest = name.encode() + b"\0" + value
    return struct.pack("<H", len(rest)) + rest


def packets(data):
    if len(data) < 20:
        return [b"\xff" + data]
    pieces = [data[i : i + 19].ljust(19, b"\0") for i in range(0, len(data), 19)]
    last = len(pieces) - 1
    return [bytes([0xFF if i == last else i]) + piece for i, piece in enumerate(pieces)]


def test_short_request():
    data = message(2, 44)
    assert data == bytes.fromhex(VECTORS[0]["message"])
    assert packets(data) == [bytes.fromhex(p) for p in VECTORS[0]["packets"]]


def test_wifi_settings():
    settings = (
        setting("LAN.CTYP", b"\1")
        + setting("LAN.CTRL", b"\1")
        + setting("LAN.WIFI", VECTORS[1]["ssid"].encode().ljust(32, b"\0"))
        + setting("LAN.WIFI.IP", b"\1")
    )
    data = message(4, 33, struct.pack("<I", 1) + settings)
    assert packets(data) == [bytes.fromhex(p) for p in VECTORS[1]["packets"]]
