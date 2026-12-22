"""Independent HS3 SPP stream framing and packed-decimal weight vectors."""

from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/ihealth-hs3.yaml").read_text(encoding="utf-8")
)
LIVE = SPEC["protocol_details"]["live_weight"]
HEADER = bytes.fromhex(LIVE["header_hex"])


def decode_weight(frame):
    assert len(frame) == LIVE["frame_length"]
    assert frame[:4] == HEADER
    digits = f"{frame[9]:02X}{frame[10]:02X}"
    if any(digit not in "0123456789" for digit in digits):
        return None
    return (1000 * int(digits[0]) + 100 * int(digits[1]) + 10 * int(digits[2]) + int(digits[3])) / 10


def decode_stream(chunks):
    buffer = bytearray()
    output = []
    for chunk in chunks:
        buffer.extend(chunk)
        while True:
            start = buffer.find(HEADER)
            if start < 0:
                keep = max(
                    (size for size in range(1, len(HEADER)) if buffer.endswith(HEADER[:size])),
                    default=0,
                )
                del buffer[: len(buffer) - keep]
                break
            if start:
                del buffer[:start]
            if len(buffer) < LIVE["frame_length"]:
                break
            frame = bytes(buffer[: LIVE["frame_length"]])
            del buffer[: LIVE["frame_length"]]
            weight = decode_weight(frame)
            if weight is not None:
                output.append(weight)
    return output, bytes(buffer)


def test_every_split_point_decodes_the_same_weight():
    vector = LIVE["synthetic_vectors"]["valid"][0]
    raw = bytes.fromhex(vector["hex"])
    for split in range(len(raw) + 1):
        decoded, remaining = decode_stream((raw[:split], raw[split:]))
        assert decoded == [vector["weight_kg"]], split
        assert remaining == b"", split


def test_noise_coalescing_and_partial_tail():
    first, second = (
        bytes.fromhex(vector["hex"])
        for vector in LIVE["synthetic_vectors"]["valid"]
    )
    decoded, remaining = decode_stream(
        (b"noise\xa0\x09", first + second + b"\xa0\x09\xa6")
    )
    assert decoded == [123.4, 802.5]
    assert remaining == HEADER[:3]


def test_non_decimal_hex_digit_is_rejected_not_read_as_uint16():
    raw = bytes.fromhex(LIVE["synthetic_vectors"]["invalid_digit"]["hex"])
    assert decode_weight(raw) is None
    assert decode_stream((raw,)) == ([], b"")


def test_spec_declares_read_only_live_subset_and_opaque_bytes():
    classic = SPEC["bluetooth_classic"]
    assert classic["profiles"][0]["secure"] is True
    assert "commands" not in SPEC
    weight = next(
        frame
        for frame in classic["serial"]["unsolicited"]
        if frame["name"] == "weight"
    )
    fields = {field["name"]: field for field in weight["format"]}
    assert weight["length"] == 11
    assert fields["opaque"]["offset"] == 4
    assert fields["opaque"]["length"] == 5
    assert fields["weight_hex_high"]["offset"] == 9
    assert fields["weight_hex_low"]["offset"] == 10
    assert SPEC["protocol_details"]["offline_history"]["manual_capacity_results"] == 200
    assert SPEC["device"]["testing"]["status"] == "untested"
