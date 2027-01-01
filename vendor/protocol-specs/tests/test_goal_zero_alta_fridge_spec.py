"""The Alta fridge frame: length byte and a 16-bit additive checksum."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/goal-zero-alta-fridge.yaml").read_text()
)


def test_every_frame_checks():
    fixed = SPEC["services"][0]["characteristics"][0]["commands"]
    frames = [bytes(command["value"]) for command in fixed.values()]
    frames += [bytes.fromhex(command["example_body"]) for command in SPEC["commands"].values()]
    assert len(frames) == 8
    for frame in frames:
        assert frame[:2] == b"\xfe\xfe"
        assert frame[2] == len(frame) - 3
        assert int.from_bytes(frame[-2:], "big") == sum(frame[:-2])


def test_settings_write_matches_its_order():
    order = SPEC["protocol_details"]["settings_write"]["order"]
    frame = bytes.fromhex(SPEC["commands"]["write_settings"]["example_body"])
    values = dict(zip(order, frame[4:-2], strict=True))
    assert values["left target"] == 4
    assert values["right target"] - 256 == -18
    assert (values["power"], values["compressor"], values["battery protection"]) == (1, 1, 2)
