# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""LG sound bar: the encrypted frame and the Bluetooth setup mask."""

from __future__ import annotations

import shutil
import subprocess
from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/lg-soundbar.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


@pytest.mark.skipif(shutil.which("openssl") is None, reason="openssl binary not available")
def test_encrypted_frame():
    tcp = DETAILS["tcp_9741"]
    frame = bytes.fromhex(tcp["example"]["frame"])
    sealed = subprocess.run(
        [
            shutil.which("openssl"),
            "enc",
            "-aes-256-cbc",
            "-K",
            tcp["encryption"]["key_ascii"].encode().hex(),
            "-iv",
            tcp["encryption"]["iv_ascii"].encode().hex(),
        ],
        input=tcp["example"]["plaintext"].encode(),
        capture_output=True,
        check=True,
    ).stdout
    assert frame == b"\x10" + len(sealed).to_bytes(4, "big") + sealed


def test_bluetooth_setup_mask():
    masking = DETAILS["ble_setup"]["masking"]
    mask = bytes.fromhex(masking["mask_hex"])
    text = masking["example"]["text"].encode()
    parts = [text[i : i + 18] for i in range(0, len(text), 18)]
    chunks = [
        bytes(b ^ mask[i % len(mask)] for i, b in enumerate(bytes([len(parts) << 4 | n]) + part))
        for n, part in enumerate(parts)
    ]
    assert chunks == [bytes.fromhex(chunk) for chunk in masking["example"]["chunks"]]
