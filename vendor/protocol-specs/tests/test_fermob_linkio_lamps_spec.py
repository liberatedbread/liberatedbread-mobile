"""Rebuild the Fermob example frame: check byte, padding, then the AES mask."""

from functools import reduce
from operator import xor

from catalogue import catalogue
from test_ge_cync_ble_mesh_spec import aes128_encrypt


def test_turn_on_frame():
    spec = catalogue()["fermob-linkio-lamps"]
    vector = spec["protocol_details"]["test_vector"]
    messages = spec["services"][0]["characteristics"][0]["commands"]
    payload = bytes(60 if item == "{level}" else item for item in messages["turn_on"]["template"])
    padded = (payload + b"\x00").ljust(15, b"\xff")
    block = bytes([reduce(xor, padded)]) + padded
    mask = aes128_encrypt(
        bytes.fromhex(vector["private_key_hex"]), bytes.fromhex(vector["nonce_hex"])
    )
    assert mask.hex() == vector["mask_hex"]
    assert block.hex() == vector["turn_on_60_plain_block_hex"]
    fire, private_key, short_with_address = 0, 2, 2
    header = fire << 5 | private_key << 3 | short_with_address
    frame = bytes([header, vector["sequence"]]) + bytes.fromhex(vector["short_address_hex"])
    frame += bytes(a ^ b for a, b in zip(block, mask, strict=True))
    assert frame.hex() == vector["turn_on_60_frame_hex"]


def test_first_byte_counts_the_rest_and_the_on_byte_carries_the_mode():
    """The app fills byte 0 with the number of bytes after it; byte 3 is mode << 4 | on."""
    messages = catalogue()["fermob-linkio-lamps"]["services"][0]["characteristics"][0]["commands"]
    for name in ("turn_on", "turn_off", "set_tunable_white", "get_state", "unregister"):
        body = messages[name].get("template") or messages[name]["value"]
        assert body[0] == len(body) - 1, name
    fixed_level = 1
    assert messages["turn_on"]["template"][3] == fixed_level << 4 | 1
    assert messages["turn_off"]["value"][3] == fixed_level << 4
