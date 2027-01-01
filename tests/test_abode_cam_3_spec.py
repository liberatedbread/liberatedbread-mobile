"""The lengths in the Abode camera setup message."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/abode-cam-3.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_setup_message_splits_into_three_texts():
    frame = example("WifiSetup")
    body = frame[8:]
    assert int.from_bytes(frame[6:8], "little") == len(body)
    texts = []
    while body:
        texts.append(body[1 : 1 + body[0]].decode())
        body = body[1 + body[0] :]
    assert texts == ["example-net", "example-pass", "KEY"]
