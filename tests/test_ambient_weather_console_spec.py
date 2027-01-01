"""The lengths and checksums of Ambient Weather setup messages."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/ambient-weather-console.yaml").read_text(
        encoding="utf-8"
    )
)


def example(name):
    return bytes.fromhex(SPEC["payload_formats"][name]["example"])


def test_messages():
    for name in ("JoinWifi", "SetServer", "SetPath"):
        message = example(name)
        assert int.from_bytes(message[2:4], "little") == len(message) - 4
        if name != "JoinWifi":
            assert message[-1] == sum(message[2:-1]) & 0xFF


def test_server_settings():
    body = example("SetServer")[4:-1]
    texts = []
    for _ in range(3):
        texts.append(body[1 : 1 + body[0]].decode())
        body = body[1 + body[0] :]
    assert texts == ["", "", "192.168.1.50"]
    assert int.from_bytes(body[:2], "big") == 8080
    assert int.from_bytes(body[2:4], "big") == 60
