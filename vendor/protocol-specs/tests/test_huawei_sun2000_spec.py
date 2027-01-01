# Copyright 2027 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Sign-in digest and frame lengths of the Huawei SUN2000 spec."""

import hashlib
import hmac
from pathlib import Path

import yaml

SPEC = yaml.safe_load(
    (Path(__file__).parent.parent / "device-specs" / "devices" / "huawei-sun2000.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def test_sign_in_vector():
    vector = DETAILS["sign_in"]["vector"]
    key = hashlib.sha256(vector["password"].encode()).digest()
    digest = hmac.new(key, bytes.fromhex(vector["challenge"]), hashlib.sha256).hexdigest()
    assert digest == vector["digest"]


def test_example_frames_have_the_right_length():
    for name, command in SPEC["commands"].items():
        frame = bytes.fromhex(command["example_body"])
        assert int.from_bytes(frame[4:6], "big") == len(frame) - 6, name
