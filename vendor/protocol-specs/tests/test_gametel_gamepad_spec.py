"""Gametel frames: the escape rule."""

import yaml

SPEC = yaml.safe_load(open("device-specs/devices/gametel-gamepad.yaml"))


def encode(payload: bytes) -> bytes:
    out = bytearray([0x02])
    for byte in payload:
        out += bytes([0x1B, byte ^ 0x20]) if byte in (0x02, 0x03, 0x1B) else bytes([byte])
    return bytes(out) + b"\x03"


def test_examples_follow_the_escape_rule():
    for example in SPEC["protocol_details"]["examples"].values():
        assert encode(bytes.fromhex(example["payload"])) == bytes.fromhex(example["frame"])


def test_reports_start_with_their_declared_prefix():
    for report, ident in zip(SPEC["bluetooth_classic"]["serial"]["unsolicited"],
                             (0x11, 0x12, 0x10), strict=True):
        assert encode(bytes([3, ident]))[:-1] == bytes.fromhex(report["prefix"])
