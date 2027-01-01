"""pHin advert: the 12-bit fields and the temperature sum give the spec's vector."""
import math
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).parent.parent / "device-specs/devices/phin-pool-monitor.yaml"
    ).read_text()
)


def low12(data: bytes, at: int) -> int:
    return data[at] | (data[at + 1] & 0x0F) << 8


def high12(data: bytes, at: int) -> int:
    return data[at] >> 4 | data[at + 1] << 4


def test_vector_decodes():
    vector = SPEC["protocol_details"]["test_vectors"][0]
    raw = bytes.fromhex(vector["hex"])
    assert int.from_bytes(raw[:2], "little") == 743
    data = raw[2:]
    at = {
        f["name"]: f["offset"] for f in SPEC["payload_formats"]["Advertisement"]["fields"]
    }
    battery = low12(data, at["battery_raw"])
    correction = (
        low12(data, at["adc_sample"]) / 2 - high12(data, at["slope_raw"])
    ) * 20000
    reference = battery * 10000
    ratio = (reference - correction) / (reference + correction)
    assert vector["expect"] == {
        "set_up": bool(data[at["flags"]] & 1),
        "sequence": data[at["sequence"]],
        "raw_ph": low12(data, at["raw_ph"]) - high12(data, at["ph_correction"]),
        "raw_orp": high12(data, at["raw_orp"]),
        "battery_raw": battery,
        "battery_percent": battery / 5 - 500,
        "raw_temperature": math.floor(10000 * ratio + 0.5),
    }
