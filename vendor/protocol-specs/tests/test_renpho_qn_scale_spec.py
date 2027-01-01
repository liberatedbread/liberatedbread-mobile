# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Checks the QN-Scale frames and the ae00 challenge example in the spec.

The challenge uses E1 from the Bluetooth Core specification (Vol 2 Part H),
written here from that document.
"""

from __future__ import annotations

from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (
        Path(__file__).resolve().parent.parent / "device-specs/devices/renpho-qn-scale.yaml"
    ).read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
FORMATS = SPEC["payload_formats"]

EXP = [pow(45, i, 257) % 256 for i in range(256)]
LOG = [EXP.index(i) for i in range(256)]
SHUFFLE = [8, 11, 12, 15, 2, 1, 6, 5, 10, 9, 14, 13, 0, 7, 4, 3]
OFFSETS = [233, 229, 223, 193, 179, 167, 149, 131]


def mix(block: list[int], key: list[int], xor_outer: bool) -> list[int]:
    return [
        (b ^ k if (i % 4 in (0, 3)) == xor_outer else (b + k) & 255)
        for i, (b, k) in enumerate(zip(block, key, strict=True))
    ]


def subkeys(key: list[int]) -> list[list[int]]:
    register = [*key, 0]
    for byte in key:
        register[16] ^= byte
    keys = [register[:16]]
    for n in range(2, 18):
        register = [(b << 3 | b >> 5) & 255 for b in register]
        bias = [EXP[EXP[(17 * n + i + 1) & 255]] for i in range(16)]
        keys.append([(register[(n - 1 + i) % 17] + bias[i]) & 255 for i in range(16)])
    return keys


def safer(key: list[int], plain: list[int], feed: bool) -> list[int]:
    keys, block = subkeys(key), plain[:]
    for turn in range(8):
        if feed and turn == 2:
            block = mix(block, plain, True)
        block = mix(block, keys[2 * turn], True)
        block = [EXP[b] if i % 4 in (0, 3) else LOG[b] for i, b in enumerate(block)]
        block = mix(block, keys[2 * turn + 1], False)
        for layer in range(4):
            if layer:
                block = [block[i] for i in SHUFFLE]
            for i in range(0, 16, 2):
                x, y = block[i], block[i + 1]
                block[i : i + 2] = [(2 * x + y) & 255, (x + y) & 255]
    return mix(block, keys[16], True)


def e1(key: bytes, challenge: bytes, address: bytes) -> bytes:
    first = safer(list(key), list(challenge), False)
    mixed = [
        ((a ^ b) + address[i % 6]) & 255
        for i, (a, b) in enumerate(zip(first, challenge, strict=True))
    ]
    second_key = [
        (k + o) & 255 if (i % 2 == 0) == (i < 8) else k ^ o
        for i, (k, o) in enumerate(zip(key, OFFSETS * 2, strict=True))
    ]
    return bytes(safer(second_key, mixed, True))


def test_qn_frames_close_under_the_checksum() -> None:
    to_scale = DETAILS["frames_to_scale"]
    names = ("unit_kg", "unit_lb", "time_example", "guest_profile_example", "end_measurement")
    frames = [to_scale[name] for name in names]
    frames += [FORMATS[n]["example"] for n in ("QNLiveBasic", "QNLiveExtended", "QNStored")]
    frames.append(DETAILS["stored_readings"]["request_basic"])
    for text in frames:
        frame = bytes.fromhex(text)
        assert frame[1] == len(frame), text
        assert frame[-1] == sum(frame[:-1]) % 256, text
    assert bytes.fromhex(FORMATS["QNLiveBasic"]["example"])[3:5] == (8000).to_bytes(2, "big")
    assert bytes.fromhex(FORMATS["Broadcast"]["example"])[17:19] == (7250).to_bytes(2, "little")


def test_challenge_example() -> None:
    gate = DETAILS["ae00_challenge"]
    key, address = bytes.fromhex(gate["key"]), bytes.fromhex(gate["address"])
    challenge = bytes.fromhex(gate["example"]["challenge"])
    assert e1(key, challenge, address).hex() == gate["example"]["answer"]
