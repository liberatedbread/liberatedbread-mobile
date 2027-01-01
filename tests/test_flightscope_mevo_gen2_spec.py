"""FlightScope Mevo Gen2: frame escaping, checksum and FLOAT40 examples."""

from pathlib import Path

import yaml

RADAR = yaml.safe_load(
    (
        Path(__file__).parents[1] / "device-specs/devices/flightscope-mevo-gen2.yaml"
    ).read_text()
)["protocol_details"]["radar"]
ESCAPES = {
    bytes.fromhex(k): bytes.fromhex(v) for k, v in RADAR["frame"]["escapes"].items()
}


def _escape(data):
    return b"".join(ESCAPES.get(bytes([b]), bytes([b])) for b in data)


def _frame(body):
    wire = _escape(body)
    checksum = (sum(wire) & 0xFFFF).to_bytes(2, "big")
    return b"\xf0" + wire + _escape(checksum) + b"\xf1"


def test_status_request_frame():
    example = bytes.fromhex(RADAR["frame"]["example"])
    assert _frame(example[1:-3]) == example
    # The sum covers the escaped bytes, so an F0 in the payload adds fd + 01.
    assert _frame(b"\x40\x10\xaa\xf0") == bytes.fromhex("f0 40 10 aa fd 01 01 f8 f1")


def test_float40_examples():
    for value, text in RADAR["numbers"]["float40_examples"].items():
        raw = bytes.fromhex(text)
        exponent = int.from_bytes(raw[:2], "big", signed=True)
        mantissa = int.from_bytes(raw[2:], "big", signed=True)
        assert abs(mantissa * 2.0 ** (exponent - 23) - float(value)) < 1e-5
