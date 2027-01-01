"""Kinetic inRide 2 and Smart Control: the two packet transforms."""

import re
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/kinetic-inride.yaml").read_text()
)
DETAILS = SPEC["protocol_details"]


def _bytes(text):
    return bytes(int(x, 16) for x in re.findall(r"[0-9a-f]{2}", text))


def _inride2_decode(wire, tables):
    k = wire[0] >> 6
    a, b = tables[(k + 1) % 4], tables[(k + 2) % 4]
    unmasked = [0] + [wire[i] ^ ((a[i - 1] + b[i - 1]) & 0xFF) for i in range(1, 20)]
    return bytes([wire[0]] + [unmasked[tables[k][i]] for i in range(19)])


def _crc8_step(value):
    for _ in range(8):
        value = (value >> 1) ^ 0xE0 if value & 1 else value >> 1
    return value


def _smart_control(body, seed, decode=False):
    state, out = _crc8_step(0x42 ^ seed), bytearray()
    for byte in body:
        out.append(byte ^ state)
        state = _crc8_step(state ^ (out[-1] if decode else byte))
    return bytes(out)


def test_inride_2_vector_decodes_to_the_published_readings():
    block = DETAILS["inride_2"]
    tables = block["transform"]["permutations"]
    assert all(sorted(t) == list(range(1, 20)) for t in tables)
    vector = block["vector"]
    plain = _inride2_decode(_bytes(vector["wire"]), tables)
    assert plain == _bytes(vector["decoded"])
    ticks, count = int.from_bytes(plain[4:8], "little"), plain[8]
    assert round(count * 19974.826517 / ticks, 2) == vector["speed_kmh"]
    cadence = int.from_bytes(plain[14:16], "little") * 0.8652 + 5.2617
    assert round(cadence, 1) == vector["cadence_rpm"]


def test_smart_control_vector_round_trips():
    vector = DETAILS["smart_control"]["vector"]
    wire, plain = _bytes(vector["wire"]), _bytes(vector["plain"])
    assert _smart_control(plain, wire[-1]) == wire[:-1]
    assert _smart_control(wire[:-1], wire[-1], decode=True) == plain
