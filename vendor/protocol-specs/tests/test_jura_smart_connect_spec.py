"""JURA's keyed half-byte coding, checked against the spec's own samples."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/jura-smart-connect.yaml").read_text()
)
CODING = SPEC["protocol_details"]["coding"]


def code(data, key):
    one, two = CODING["table_1"], CODING["table_2"]
    left, right = key >> 4, key & 15
    out, n = [], 0
    for byte in data:
        pair = []
        for d in (byte >> 4, byte & 15):
            h = n >> 4
            a = one[(d + n + left) % 16]
            b = two[(a + right + h - n - left) % 16]
            c = one[(b + left + n - right - h) % 16]
            pair.append((c - n - left) % 16)
            n += 1
        out.append(pair[0] << 4 | pair[1])
    return bytes(out)


def test_samples_code_and_decode():
    for sample in CODING["samples"]:
        plain, coded = bytes.fromhex(sample["plain"]), bytes.fromhex(sample["coded"])
        assert code(plain, sample["key"]) == coded
        assert code(coded, sample["key"]) == plain


def test_coding_is_its_own_inverse_for_every_key():
    data = bytes(range(20))
    assert all(code(code(data, key), key) == data for key in range(256))
