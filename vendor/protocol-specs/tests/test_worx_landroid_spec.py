"""Check the Landroid Bluetooth framing against the spec's own vectors."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/worx-landroid.yaml").read_text()
)


def split(message: bytes, mtu: int) -> list[bytes]:
    size = min(512, mtu - 3) - 4
    chunks = [message[i : i + size] for i in range(0, len(message), size)] or [b""]
    total = len(chunks).to_bytes(2, "little")
    return [total + index.to_bytes(2, "little") + data for index, data in enumerate(chunks, 1)]


def test_framing_vectors():
    vectors = SPEC["protocol_details"]["bluetooth"]["test_vectors"]
    assert {len(vector["frames"]) > 1 for vector in vectors} == {True, False}
    for vector in vectors:
        frames = [bytes.fromhex(frame) for frame in vector["frames"]]
        assert split(vector["json"].encode(), vector["mtu"]) == frames
