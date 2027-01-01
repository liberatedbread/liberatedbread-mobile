"""MetaWatch SW12: frame checksum."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "metawatch-sw12.yaml"
    ).read_text(encoding="utf-8")
)


def crc(data):
    value = 0xFFFF
    for byte in data:
        value ^= int(f"{byte:08b}"[::-1], 2) << 8
        for _ in range(8):
            value = ((value << 1) ^ 0x1021 if value & 0x8000 else value << 1) & 0xFFFF
    return value


def test_every_complete_frame():
    assert crc(b"123456789") == 0x89F6
    frames = {name: bytes(c["value"]) for name, c in SPEC["commands"].items() if "value" in c}
    for name, vector in SPEC["protocol_details"]["test_vectors"].items():
        frames[f"vector {name}"] = bytes.fromhex(vector["frame"])
    for name, frame in frames.items():
        assert frame[0] == 1 and frame[1] == len(frame), name
        assert int.from_bytes(frame[-2:], "little") == crc(frame[:-2]), name


def test_template_lengths():
    sizes = {"uint8": 1, "uint16": 2}
    for name, command in SPEC["commands"].items():
        if "template" not in command:
            continue
        total = 0
        for part in command["template"]:
            if isinstance(part, int):
                total += 1
            else:
                param = command["parameters"][part.strip("{}")]
                total += sizes.get(param["type"]) or param["max_length"]
        assert command["template"][1] == total, name
