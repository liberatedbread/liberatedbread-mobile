"""Rebuild every packet in bluetooth-mesh-light.yaml from the rules it states.

The two `standard_samples` are the sample messages printed in the Bluetooth Mesh
specification, so the key derivation, encryption and obscuring below are checked
against the standard rather than against themselves. `worked_examples` then uses
the same code to produce light messages.
"""

from pathlib import Path

import pytest
import yaml
from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESCCM
from cryptography.hazmat.primitives.cmac import CMAC

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/bluetooth-mesh-light.yaml").read_text(encoding="utf-8")
)
DETAILS = SPEC["protocol_details"]
SAMPLES = DETAILS["standard_samples"]
KEYS = SAMPLES["keys"]
NET_KEY = bytes.fromhex(KEYS["network_key"])
APP_KEY = bytes.fromhex(KEYS["application_key"])
DEV_KEY = bytes.fromhex(KEYS["device_key"])


def cmac(key, data):
    c = CMAC(algorithms.AES(key))
    c.update(data)
    return c.finalize()


def s1(text):
    return cmac(bytes(16), text)


def k2(net_key):
    t = cmac(s1(b"smk2"), net_key)
    t1 = cmac(t, b"\x00\x01")
    t2 = cmac(t, t1 + b"\x00\x02")
    t3 = cmac(t, t2 + b"\x00\x03")
    return t1[15] & 0x7F, t2, t3


def k3(net_key):
    return cmac(cmac(s1(b"smk3"), net_key), b"id64\x01")[8:]


def k4(app_key):
    return cmac(cmac(s1(b"smk4"), app_key), b"id6\x01")[15] & 0x3F


def ecb(key, block):
    enc = Cipher(algorithms.AES(key), modes.ECB()).encryptor()
    return enc.update(block) + enc.finalize()


def upper_transport(key, nonce_type, message, seq, src, dst, iv, label=None):
    nonce = (
        bytes([nonce_type, 0])
        + seq.to_bytes(3, "big")
        + src.to_bytes(2, "big")
        + dst.to_bytes(2, "big")
        + iv.to_bytes(4, "big")
    )
    return AESCCM(key, tag_length=4).encrypt(nonce, message, label)


def lower_transport(upper, seq, aid):
    """Split into lower transport PDUs; `aid` is None for a device key."""
    head = 0 if aid is None else 0x40 | aid
    if len(upper) <= 15:
        return [bytes([head]) + upper]
    parts = [upper[i : i + 12] for i in range(0, len(upper), 12)]
    out = []
    for i, part in enumerate(parts):
        info = (seq & 0x1FFF) << 10 | i << 5 | (len(parts) - 1)
        out.append(bytes([0x80 | head]) + info.to_bytes(3, "big") + part)
    return out


def network_pdu(transport, seq, src, dst, ttl, iv):
    nid, enc_key, priv_key = k2(NET_KEY)
    head = bytes([ttl]) + seq.to_bytes(3, "big") + src.to_bytes(2, "big")
    nonce = b"\x00" + head + b"\x00\x00" + iv.to_bytes(4, "big")
    body = AESCCM(enc_key, tag_length=4).encrypt(nonce, dst.to_bytes(2, "big") + transport, None)
    pad = ecb(priv_key, bytes(5) + iv.to_bytes(4, "big") + body[:7])
    hidden = bytes(a ^ b for a, b in zip(head, pad, strict=False))
    return bytes([(iv & 1) << 7 | nid]) + hidden + body


def open_network_pdu(pdu, iv):
    nid, enc_key, priv_key = k2(NET_KEY)
    assert pdu[0] & 0x7F == nid
    pad = ecb(priv_key, bytes(5) + iv.to_bytes(4, "big") + pdu[7:14])
    head = bytes(a ^ b for a, b in zip(pdu[1:7], pad, strict=False))
    nonce = b"\x00" + head + b"\x00\x00" + iv.to_bytes(4, "big")
    plain = AESCCM(enc_key, tag_length=8 if head[0] & 0x80 else 4).decrypt(nonce, pdu[7:], None)
    return head, plain[:2], plain[2:]


def build(example):
    iv, seq = example["iv_index"], example["sequence"]
    src, dst = example["source"], example["destination"]
    message = bytes.fromhex(example["access_message"])
    if example["key"] == "application":
        key, nonce_type, aid = APP_KEY, 1, k4(APP_KEY)
    else:
        key, nonce_type, aid = DEV_KEY, 2, None
    label = bytes.fromhex(example["label_uuid"]) if "label_uuid" in example else None
    upper = upper_transport(key, nonce_type, message, seq, src, dst, iv, label)
    return [
        network_pdu(part, seq + i, src, dst, example["ttl"], iv).hex()
        for i, part in enumerate(lower_transport(upper, seq, aid))
    ]


def proxy_frames(pdu, room):
    parts = [pdu[i : i + room - 1] for i in range(0, len(pdu), room - 1)]
    if len(parts) == 1:
        return [b"\x00" + pdu]
    marks = [0x40] + [0x80] * (len(parts) - 2) + [0xC0]
    return [bytes([m]) + p for m, p in zip(marks, parts, strict=True)]


def test_key_derivation_matches_the_standard():
    nid, enc_key, priv_key = k2(NET_KEY)
    assert nid == KEYS["network_id_7bit"]
    assert enc_key.hex() == KEYS["encryption_key"]
    assert priv_key.hex() == KEYS["privacy_key"]
    assert k3(NET_KEY).hex() == KEYS["network_id_64bit"]
    assert k4(APP_KEY) == KEYS["application_key_id"]


@pytest.mark.parametrize("example", SAMPLES["messages"], ids=lambda e: e["name"])
def test_standard_sample_messages(example):
    assert build(example) == example["network_pdus"]


@pytest.mark.parametrize("example", DETAILS["worked_examples"], ids=lambda e: e["name"])
def test_worked_examples(example):
    pdus = build(example)
    assert pdus == example["network_pdus"]
    frames = [f.hex() for p in pdus for f in proxy_frames(bytes.fromhex(p), 20)]
    assert frames == example["proxy_writes"]
    assert all(len(f) <= 40 for f in frames), "must fit the default 20-byte write"
    head, dst, _ = open_network_pdu(bytes.fromhex(pdus[0]), example["iv_index"])
    assert head[0] == example["ttl"]
    assert int.from_bytes(dst, "big") == example["destination"]


def test_a_changed_packet_is_refused():
    example = DETAILS["worked_examples"][0]
    pdu = bytearray.fromhex(example["network_pdus"][0])
    pdu[-1] ^= 1
    with pytest.raises(InvalidTag):
        open_network_pdu(bytes(pdu), example["iv_index"])


def test_worked_examples_use_the_opcodes_in_the_table():
    opcodes = {m["opcode"]: m for m in DETAILS["light_messages"]["set"]}
    for example in DETAILS["worked_examples"]:
        message = bytes.fromhex(example["access_message"])
        size = 2 if message[0] & 0x80 else 1
        entry = opcodes.get(message[:size].hex())
        if entry:
            assert len(message) - size == entry["length"], example["name"]


def test_nothing_is_offered_as_a_plain_write():
    """A raw write of a light message does nothing: it must be encrypted first."""
    for service in SPEC["services"]:
        for characteristic in service["characteristics"]:
            assert "commands" not in characteristic
    assert SPEC["device"]["integration"] == "identify_only"


def test_schedule_example_unpacks_to_the_values_it_states():
    schedules = SPEC["protocol_details"]["schedules"]
    example = schedules["entry_bits"]["example"]
    message = bytes.fromhex(example["access_message"])
    opcodes = {entry["name"]: entry["opcode"] for entry in schedules["messages"]}
    assert message[:1].hex() == opcodes["Set schedule"] and len(message) == 11
    packed, found = int.from_bytes(message[1:], "little"), {}
    for field in schedules["entry_bits"]["fields"]:
        found[field["name"]] = packed & ((1 << field["bits"]) - 1)
        packed >>= field["bits"]
    assert packed == 0 and found == example["values"]
