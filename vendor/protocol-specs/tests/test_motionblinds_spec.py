"""Check the Motionblinds envelope: timestamp, PKCS#7 and AES-128-ECB."""

from datetime import datetime
from pathlib import Path

import yaml
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

SPEC = Path(__file__).parent.parent / "device-specs/devices/motionblinds.yaml"


def _stamp(when: datetime) -> bytes:
    fields = (when.year - 2000, when.month, when.day, when.hour, when.minute, when.second)
    return bytes(fields) + (when.microsecond // 1000).to_bytes(2, "big")


def _commands(spec: dict) -> dict:
    characteristics = spec["services"][0]["characteristics"]
    return next(c["commands"] for c in characteristics if "commands" in c)


def test_envelope_vectors():
    spec = yaml.safe_load(SPEC.read_text())
    envelope = spec["protocol_details"]["envelope"]
    key = bytes.fromhex(envelope["key_hex"])
    assert key.decode() == envelope["key_ascii"]
    for vector in envelope["test_vectors"]:
        plain = bytes.fromhex(vector["plaintext"])
        pad = 16 - len(plain) % 16
        encryptor = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
        sent = encryptor.update(plain + bytes([pad]) * pad) + encryptor.finalize()
        assert sent.hex() == vector["ciphertext"], vector["name"]
    opening = bytes(_commands(spec)["open"]["value"])
    when = datetime(2015, 3, 4, 5, 6, 7, 999000)
    assert (opening + _stamp(when)).hex() == envelope["test_vectors"][0]["plaintext"]


def test_first_byte_counts_the_rest():
    for name, command in _commands(yaml.safe_load(SPEC.read_text())).items():
        parts = command.get("value") or command["template"]
        size = sum(8 if part == "{phone_id}" else 1 for part in parts)
        assert parts[0] == size - 1, name
