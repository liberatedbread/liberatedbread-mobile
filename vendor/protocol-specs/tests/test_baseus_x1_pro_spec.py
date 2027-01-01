# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Baseus X1 Pro: the frame head, the login hash and the cipher."""

from __future__ import annotations

import hashlib
import shutil
import struct
import subprocess
from pathlib import Path

import pytest
import yaml

SPEC = yaml.safe_load(
    (Path(__file__).resolve().parents[1] / "device-specs/devices/baseus-x1-pro.yaml").read_text(
        encoding="utf-8"
    )
)
DETAILS = SPEC["protocol_details"]


def test_frame_and_data_packet():
    examples = DETAILS["examples"]
    body = examples["turn_command_payload"].encode()
    head = struct.pack("<IBBHHHHHQ", 0x55AA55AA, 0x10, 0xD2, 0, 1, 1, len(body), 387, 0)
    frame = head + body
    assert len(head) == DETAILS["frame"]["size"]
    assert frame.hex() == examples["turn_command_frame"]
    for field in DETAILS["frame"]["fields"][1:]:
        assert field["offset"] + field["length"] <= len(head)
    packet = struct.pack(">BBHBBH", 0xF1, 0xD0, len(frame) + 4, 0xD1, 0, 7)
    assert packet.hex() == examples["data_packet_head"]


def test_login_hash():
    login = DETAILS["login"]["example"]
    text = f"{login['username']}:{login['random']}:{login['password']}"
    assert hashlib.md5(text.encode()).hexdigest() == login["auth"]


@pytest.mark.skipif(shutil.which("openssl") is None, reason="openssl binary not available")
def test_cipher():
    example = DETAILS["encryption"]["example"]
    key = hashlib.md5((example["password"] + "xmitech").encode()).hexdigest()
    sealed = subprocess.run(
        [shutil.which("openssl"), "enc", "-aes-128-ecb", "-K", key],
        input=example["plaintext"].encode(),
        capture_output=True,
        check=True,
    ).stdout
    assert sealed.hex() == example["ciphertext"]
