"""Check the 20-byte valve and schedule vectors of the Galcon 6100BT spec."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "device-specs/devices/galcon-gl6100bt.yaml"


def _details() -> dict:
    return yaml.safe_load(SPEC.read_text(encoding="utf-8"))["protocol_details"]


def _frame(**places: int) -> bytes:
    frame = bytearray(20)
    for place, value in places.items():
        frame[int(place[1:])] = value
    return bytes(frame)


def test_valve_vectors() -> None:
    vectors = {v["operation"]: bytes.fromhex(v["hex"]) for v in _details()["test_vectors"]}
    assert vectors["open zone 2 for 7 min"] == _frame(b1=0x80 | 2, b4=7)
    assert vectors["open zone 4 for 1 h 5 min"] == _frame(b1=0x80 | 4, b3=1, b4=5)
    assert vectors["close zone 2"] == _frame(b0=2)
    assert vectors["rain off, 3 days"] == _frame(b2=1, b6=3)
    assert vectors["seasonal adjustment 110 %"] == _frame(b2=2, b7=110)


def test_schedule_vectors() -> None:
    weekly, interval = (bytes.fromhex(v["hex"]) for v in _details()["schedule_vectors"])
    assert len(weekly) == len(interval) == 20
    assert (weekly[0], weekly[1], weekly[2], weekly[4]) == (2, 1, 0, 0x7F)
    assert (weekly[5], weekly[6], weekly[7], weekly[13], weekly[14]) == (7, 0, 0xFF, 0x80, 0)
    assert (interval[2], interval[4], interval[5], interval[6]) == (12, 0x80, 9, 15)
    assert (interval[13] - 0x80, interval[14] - 0xC0) == (2, 3)
