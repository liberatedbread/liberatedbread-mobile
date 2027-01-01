"""Sony SmartWatch 2: message headers."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1]
        / "device-specs"
        / "devices"
        / "sony-smartwatch-sw2.yaml"
    ).read_text(encoding="utf-8")
)


def test_message_lengths_and_numbers():
    details = SPEC["protocol_details"]
    for name, command in SPEC["commands"].items():
        total = 0
        for part in command["template"]:
            if isinstance(part, int):
                total += 1
            else:
                param = command["parameters"][part.strip("{}")]
                total += {"uint16": 2, "uint32": 4, "int32": 4}.get(param["type"]) or param[
                    "max_length"
                ]
        head = bytes(command["template"][:8])
        assert int.from_bytes(head[:4], "little") == total, name
        assert int.from_bytes(head[4:8], "little") in details["messages"], name
    for vector in details["test_vectors"].values():
        frame = bytes.fromhex(vector["frame"])
        assert int.from_bytes(frame[:4], "little") == len(frame)


def test_reset_question_can_only_send_zeros():
    command = SPEC["commands"]["ask_reset_state"]
    assert command["advanced"] is True
    assert command["template"][-6:] == [0] * 6
    assert list(command["parameters"]) == ["message_id"]
