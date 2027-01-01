"""Modbus vectors of the litime-solar-mppt and solarlife-mppt specs."""

# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0

from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).parents[1] / "device-specs" / "devices"


def load(stem):
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text())


def crc16_modbus(data: bytes) -> int:
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


@pytest.mark.parametrize("stem", ["litime-solar-mppt", "solarlife-mppt"])
def test_every_request_has_a_valid_crc(stem):
    chars = load(stem)["services"][0]["characteristics"]
    commands = [c for ch in chars for c in ch.get("commands", {}).values()]
    assert len(commands) >= 3
    for command in commands:
        assert crc16_modbus(bytes(command["value"])) == 0


def test_sample_answer_reads_as_described():
    spec = load("litime-solar-mppt")
    sample = bytes.fromhex(spec["protocol_details"]["sample_answer"])
    assert len(sample) == 43
    assert crc16_modbus(sample) == 0
    fields = {f["name"]: f for f in spec["services"][0]["characteristics"][0]["format"]}

    def read(name):
        field = fields[name]
        raw = sample[field["offset"] : field["offset"] + field["length"]]
        return int.from_bytes(raw, "big") * field.get("scale", 1)

    assert read("battery_voltage") == pytest.approx(14.3)
    assert read("battery_current") == pytest.approx(14.81)
    assert read("battery_power") == 211
    assert read("pv_voltage") == pytest.approx(80.1)
    assert read("energy_today") == 1210
    assert read("running_days") == 3
    assert read("load_on") == 0x80
    assert read("charge_mode") == 4
    assert read("energy_total") == 6112
