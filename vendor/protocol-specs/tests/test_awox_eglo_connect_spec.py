"""AwoX and Lume Cube panels use the Telink mesh scheme: rebuild their vectors."""

import pytest
from catalogue import catalogue
from test_ge_cync_ble_mesh_spec import encrypt_command, np_bytes, te, xor


def session(vectors, device_random):
    np = np_bytes(vectors["mesh_name"], vectors["mesh_password"])
    client_random = bytes.fromhex(vectors["client_random_hex"])
    assert vectors["login_write_hex"] == (b"\x0c" + client_random + te(client_random, np)[:8]).hex()
    key = te(np, client_random + device_random)
    assert vectors["session_key_hex"] == key.hex()
    return key


@pytest.mark.parametrize("name", ["power_on", "set_color_ff8000", "white_brightness_64_all"])
def test_awox_vectors(name):
    vectors = catalogue()["awox-eglo-connect"]["protocol_details"]["test_vectors"]
    key = session(vectors, bytes.fromhex(vectors["device_random_hex"]))
    row = vectors["commands"][name]
    plain = bytes.fromhex(row["plain_hex"])
    assert plain[8:10] == b"\x60\x01"
    assert encrypt_command(key, vectors["connected_mac"], plain).hex() == row["wire_hex"]


def test_lume_panel_vector():
    vectors = catalogue()["lume-cube-panel-pro"]["protocol_details"]["test_vectors"]
    reply = bytes.fromhex(vectors["device_reply_hex"])
    key = session(vectors, reply[1:9])
    plain = (vectors["sequence"].to_bytes(3, "little") + bytes.fromhex("00000000d0110201")).ljust(
        20, b"\x00"
    )
    # address_bytes is already least-significant first; the helper wants printed order.
    mac = "0000" + bytes.fromhex(vectors["address_bytes_hex"])[::-1].hex()
    wire = encrypt_command(key, mac, plain)
    assert wire.hex() == vectors["turn_on_wire_hex"]
    nonce = bytes.fromhex(vectors["address_bytes_hex"]) + b"\x01" + wire[:3]
    assert xor(wire[5:20], te(key, b"\x00" + nonce)) == plain[5:20]
