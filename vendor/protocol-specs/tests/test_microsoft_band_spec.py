"""Microsoft Band: request framing."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parents[1] / "device-specs" / "devices" / "microsoft-band.yaml"
    ).read_text(encoding="utf-8")
)


def test_requests_match_the_command_table():
    tables = SPEC["protocol_details"]["commands"]
    known = {number for table in tables.values() for number in table}
    for name, command in SPEC["commands"].items():
        frame = command.get("value") or command["template"]
        if not isinstance(frame[0], int):
            continue  # data sent after a header
        assert frame[0] == len(frame) - 1, name
        assert frame[1:3] == [0xF9, 0x2E], name
        number = frame[3] | frame[4] << 8
        assert number in known, name
        reads = bool(number & 0x80)
        size = int.from_bytes(bytes(frame[5:9]), "little")
        if reads:
            assert int.from_bytes(bytes(frame[9:13]), "little") == size, name
            assert command["response"]["length"] == size + 6, name
