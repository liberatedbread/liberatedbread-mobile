"""Pix Backpack upload order and bytes."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs" / "devices" / "pix-backpack.yaml").read_text(encoding="utf-8")
)
UPLOAD = SPEC["protocol_details"]["upload"]


def u16(value):
    return value.to_bytes(2, "little")


def upload(palette, frames, ms, direction):
    """Every write of one upload, from the opcode table: call id, opcode, payload."""
    calls = [(7, u16(0) + b"\x00"), (2, b"\x00")]
    for start in range(0, len(palette), 160):
        rgb = b"".join(bytes(c) for c in palette[start : start + 160])
        calls.append((1, bytes([start]) + rgb))
    calls += [(0, u16(n) + u16(0) + bytes(frame)) for n, frame in enumerate(frames)]
    calls += [
        (3, u16(0) + u16(ms) * len(frames)),
        (4, bytes([direction])),
        (2, bytes([len(frames)])),
    ]
    return [bytes([n % 256, opcode]) + payload for n, (opcode, payload) in enumerate(calls)]


def test_example_upload():
    example = UPLOAD["example"]
    writes = upload(
        example["palette_rgb"], example["frames"], example["frame_ms"], example["direction"]
    )
    assert [w.hex() for w in writes] == example["writes_hex"]


def test_steps_name_real_commands_in_the_sent_order():
    for service in SPEC["services"][:2]:
        commands = service["characteristics"][0]["commands"]
        # Element 1 of every template is the opcode.
        opcodes = [commands[step["command"]]["template"][1] for step in UPLOAD["steps"]]
        assert opcodes == [7, 2, 1, 1, 0, 3, 4, 2, 5]
        assert 160 * 3 == commands["set_palette"]["parameters"]["rgb"]["max_length"]


def test_image_feature_opens_with_the_first_two_steps():
    feature = next(f for f in SPEC["features"] if f["type"] == "image_upload")
    assert feature["session_open"] == [s["command"] for s in UPLOAD["steps"][:2]]


def test_base_rules_point_at_the_two_services():
    legacy, other = SPEC["protocol_details"]["base_selection"]["rules"]
    declared = [service["uuid"] for service in SPEC["services"][:2]]
    assert legacy["if_service"] in declared
    assert other["use_base"].replace("xxxx", "0100") in declared
    assert legacy["use_base"].replace("xxxx", "0100") == legacy["if_service"]
