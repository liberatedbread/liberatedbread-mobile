"""Intex vectors: checksum and length of every frame, and two status replies."""
import json
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs/devices/intex-spa.yaml").read_text()
)
DETAILS = SPEC["protocol_details"]


def check(text: str) -> bytes:
    frame = bytes.fromhex(text)
    assert frame[-1] == 255 - sum(frame[:-1]) % 255, text
    assert frame[2] == len(frame) - 2
    return frame


def test_every_frame_is_well_formed():
    bodies = [json.loads(c["body"]) for c in SPEC["commands"].values()]
    frames = [b["data"] for b in bodies if b["type"] == 1]
    assert len(frames) == 7
    for text in frames:
        check(text)
    for unit in ("celsius", "fahrenheit"):
        for degrees, text in DETAILS["set_temperature_frames"][unit].items():
            assert check(text)[5] == int(degrees)


def test_status_vectors_decode():
    fields = {
        f["name"]: f for f in SPEC["commands"]["read_status"]["response"]["format"]
    }
    for vector in DETAILS["test_vectors"]:
        # Replies count from the length byte to the checksum too.
        frame = check(vector["hex"])
        assert frame[fields["water_temperature"]["offset"]] == vector["water"]
        assert frame[fields["target_temperature"]["offset"]] == vector["target"]
        for name in ("power", "filter", "heater"):
            assert frame[5] & fields[name]["mask"]
        assert not frame[5] & fields["jets"]["mask"]
