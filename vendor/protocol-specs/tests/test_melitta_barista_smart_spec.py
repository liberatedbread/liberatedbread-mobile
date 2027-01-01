"""The Melitta frame: inverted sum and RC4."""

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parents[1] / "device-specs/devices/melitta-barista-smart.yaml").read_text(encoding="utf-8")
)


def rc4(key, data):
    state = list(range(256))
    j = 0
    for i in range(256):
        j = (j + state[i] + key[i % len(key)]) & 0xFF
        state[i], state[j] = state[j], state[i]
    i = j = 0
    out = bytearray()
    for byte in data:
        i = (i + 1) & 0xFF
        j = (j + state[i]) & 0xFF
        state[i], state[j] = state[j], state[i]
        out.append(byte ^ state[(state[i] + state[j]) & 0xFF])
    return bytes(out)


def test_status_request_vector():
    frame = SPEC["protocol_details"]["frame"]
    vector = frame["test_vector"]
    letters = vector["request"].encode()
    plain = bytes.fromhex(vector["prefix"])
    plain += bytes([~sum(letters + plain) & 0xFF])
    built = b"S" + letters + rc4(frame["key_ascii"].encode(), plain) + b"E"
    assert rc4(b"Key", b"Plaintext").hex() == "bbf316e8d940af0ad3"
    assert built.hex() == vector["frame"]
