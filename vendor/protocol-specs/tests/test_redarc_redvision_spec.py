"""Frame/field decode vectors for REDARC RedVision RBUS.

These reproduce the rules and vectors recorded in
device-specs/devices/redarc-redvision.yaml, using the standard library only.
"""

import struct


def pgn_of(can_id):
    """can_id is 4 bytes [pri/dp][PF][PS][source]."""
    b0, pf, ps, _src = can_id
    dp = b0 & 1
    if pf >= 240:
        return (dp << 16) | (pf << 8) | ps
    return (dp << 16) | (pf << 8)  # PS is a destination; omitted


def field(payload8, byte, bit, width_bits):
    value = struct.unpack("<Q", bytes(payload8))[0]
    mask = (1 << width_bits) - 1
    return (value >> (byte * 8 + bit)) & mask


def test_pgn_global_when_pf_ge_240():
    # PF=0xFF (>=240), PS=0xEC, dp=0 -> PGN 0xFFEC = 65516
    assert pgn_of([0x00, 0xFF, 0xEC, 0x24]) == 0xFFEC


def test_pgn_omits_ps_when_pf_lt_240():
    # PF=0xEF (<240) -> PS is a destination address, not part of the PGN
    assert pgn_of([0x00, 0xEF, 0x24, 0x00]) == 0xEF00


def test_soc_byte0_percent():
    # 127236: state of charge is byte0 as a plain percent.
    payload = [87, 0, 0, 0, 0, 0, 0, 0]
    assert field(payload, 0, 0, 8) == 87


def test_time_remaining_offset_and_scale():
    # 127236: time remaining byte2 u16, value = (raw - 32127) * 5 minutes.
    # raw = 32127 -> 0 minutes.
    raw = 32127
    payload = [0, 0, raw & 0xFF, (raw >> 8) & 0xFF, 0, 0, 0, 0]
    got = field(payload, 2, 0, 16)
    assert got == raw
    assert (got - 32127) * 5 == 0


def test_battery_current_offset():
    # 127234: current byte0 i32, value = (raw - 1000000) * 0.001 A.
    # raw = 1000000 -> 0 A.
    raw = 1000000
    payload = list(struct.pack("<I", raw)) + [0, 0, 0, 0]
    got = field(payload, 0, 0, 32)
    assert got == raw
    assert round((got - 1000000) * 0.001, 3) == 0.0


def test_set_output_vector():
    # Channel 7 ON to node 0x24: 2f0024fa08cb00030701000000
    dest, channel, value = 0x24, 7, 1
    frame = bytes(
        [0x2F, 0x00, dest, 0xFA, 0x08, 0xCB, 0x00, 0x03, channel, value, 0x00, 0x00, 0x00]
    )
    assert frame.hex() == "2f0024fa08cb00030701000000"


def test_battery_pgn_uses_the_data_page_bit():
    # The state-of-charge message, PGN 127236 = 0x1F104, has data page 1.
    assert pgn_of([0x19, 0xF1, 0x04, 0x08]) == 127236


def test_solar_current_has_the_same_offset_as_the_battery():
    # 127496: 5.25 A is sent as 1005250.
    payload = list(struct.pack("<IH", 1005250, 18500)) + [1, 0xFF]
    assert round((field(payload, 0, 0, 32) - 1000000) * 0.001, 3) == 5.25
    assert field(payload, 4, 0, 16) * 0.001 == 18.5


def test_fault_status_is_in_byte_four():
    # 126978: code 0x8110 (low charge), flags 1, active.
    payload = [0x10, 0x81, 0x01, 0x00, 0xFD, 0xFF, 0xFF, 0xFF]
    assert field(payload, 0, 0, 16) == 0x8110
    assert field(payload, 4, 0, 2) == 1
