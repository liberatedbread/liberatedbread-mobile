"""BRAVEN Ready speakers: GAIA frames and the optional XOR."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"
SPEC = yaml.safe_load((DEVICES / "braven-ready-speakers.yaml").read_text())


def _gaia(command: int, data: bytes = b"", checksum: bool = False) -> bytes:
    frame = bytes([0xFF, 1, int(checksum), len(data), 0x00, 0x0A]) + command.to_bytes(2, "big") + data
    if checksum:
        xor = 0
        for byte in frame:
            xor ^= byte
        frame += bytes([xor])
    return frame


def test_frames():
    vectors = SPEC["protocol_details"]["test_vectors"]
    commands = SPEC["commands"]
    assert _gaia(0x0300) == bytes(commands["read_api_version"]["value"])
    assert _gaia(0x0302) == bytes(commands["read_battery"]["value"])
    assert _gaia(0x0300, checksum=True).hex(" ") == vectors["version_request_with_checksum"]
    assert _gaia(0x0302, checksum=True).hex(" ") == vectors["battery_request_with_checksum"]
    assert _gaia(0x8300, bytes([0, 1, 2, 3]), True).hex(" ") == vectors["version_answer"]["hex"]
    millivolts = vectors["battery_answer"]["millivolts"].to_bytes(2, "big")
    assert _gaia(0x8302, b"\0" + millivolts, True).hex(" ") == vectors["battery_answer"]["hex"]
