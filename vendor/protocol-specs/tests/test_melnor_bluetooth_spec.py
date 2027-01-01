"""Check the Melnor device clock vector and the battery scaling."""

from datetime import datetime
from pathlib import Path

import pytest
import yaml

SPEC = Path(__file__).parent.parent / "device-specs/devices/melnor-bluetooth.yaml"


def test_clock_and_battery():
    spec = yaml.safe_load(SPEC.read_text())
    vector = spec["protocol_details"]["clock"]["test_vector"]
    local = datetime.fromisoformat(vector["local_time"])
    seconds = int((local - datetime(2000, 1, 1)).total_seconds())
    assert seconds.to_bytes(4, "big").hex() == vector["bytes"]

    chars = {c["uuid"][4:8]: c for s in spec["services"] for c in s["characteristics"]}
    field = chars["ec08"]["format"][0]
    # 02 a8 is 2.65625 V, which the open library's own test reads as 55 %.
    percent = 0x02A8 * field["scale"] + field["value_offset"]
    assert percent == pytest.approx((2 + 0xA8 / 256 - 2.35) * 181.818, abs=0.01)
