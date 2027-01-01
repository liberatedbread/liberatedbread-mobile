# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Parse a made-up Tablo discovery answer with the field table of the spec."""

from pathlib import Path

import yaml

SPEC = Path(__file__).resolve().parent.parent / "device-specs/devices/tablo-dvr.yaml"


def test_fields_tile_the_answer_and_parse_a_sample():
    spec = yaml.safe_load(SPEC.read_text(encoding="utf-8"))
    answer = spec["protocol_details"]["discovery_answer"]
    values = ["bNgR", "tablo-example", "192.0.2.10", "SID_EXAMPLE", "tablo", "quad"]
    packet = b""
    for field, value in zip(answer["fields"], values, strict=True):
        assert field["offset"] == len(packet)
        packet += value.encode().ljust(field["length"], b"\0")
    assert len(packet) == answer["length"] == 140
    parsed = [
        packet[f["offset"] : f["offset"] + f["length"]].split(b"\0")[0].decode()
        for f in answer["fields"]
    ]
    assert parsed == values
    probe = spec["device"]["discovery"]["methods"][0]["udp_broadcast"]["probe_hex"]
    assert bytes.fromhex(probe) == b"BnGr"
