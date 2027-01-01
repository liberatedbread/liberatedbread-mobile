"""Check the TCP 45000 frames in the Ecowitt spec against its stated rules."""

import pathlib
import struct

import yaml

SPEC = yaml.safe_load(
    (pathlib.Path(__file__).parents[1] / "device-specs/devices/ecowitt-gateways.yaml").read_text()
)
VECTORS = {v["name"]: v for v in SPEC["protocol_details"]["tcp_45000"]["test_vectors"]}


def test_every_frame_has_the_stated_checksum():
    for vector in VECTORS.values():
        frame = bytes.fromhex(vector["bytes"])
        assert frame[:2] == b"\xff\xff"
        assert sum(frame[2:-1]) & 0xFF == frame[-1], vector["name"]
    probe = SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"]
    assert bytes.fromhex(probe) == bytes.fromhex(VECTORS["search, UDP 46000"]["bytes"])


def test_live_data_decodes():
    vector = VECTORS["made-up live answer"]
    frame = bytes.fromhex(vector["bytes"])
    assert struct.unpack(">H", frame[3:5])[0] == len(frame) - 2
    items = {
        0x01: ("indoor_temperature_c", ">h", 10),
        0x02: ("outdoor_temperature_c", ">h", 10),
        0x06: ("indoor_humidity", ">B", 1),
        0x08: ("absolute_pressure_hpa", ">H", 10),
    }
    data, out = frame[5:-1], {}
    while data:
        name, fmt, scale = items[data[0]]
        size = struct.calcsize(fmt)
        out[name] = struct.unpack(fmt, data[1 : 1 + size])[0] / scale
        data = data[1 + size :]
    assert out == vector["decoded"]
