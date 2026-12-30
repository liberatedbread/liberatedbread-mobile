"""Pentair ScreenLogic spec vectors.

Transcribes the published framing rule (8-byte little-endian header: u16
message id, u16 message code, u32 payload length) with nothing but the
standard library, rebuilds every command frame the spec declares, and decodes
the spec's own synthetic discovery, status, chlorinator, pump and chemistry
replies. Imports none of this repository's code.
"""

import re
import struct
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = yaml.safe_load(
    (ROOT / "device-specs/devices/pentair-screenlogic.yaml").read_text(encoding="utf-8")
)
PROTOCOL = SPEC["protocol_details"]["screenlogic_protocol"]
COMMANDS = SPEC["commands"]
FORMATS = SPEC["payload_formats"]

PLACEHOLDER = re.compile(r"^\{(\w+)\}$")
WIDTH = {"uint8": "B", "uint16": "H", "uint32": "I", "int32": "i"}


def frame(message_id: int, code: int, payload: bytes = b"") -> bytes:
    return struct.pack("<HHI", message_id, code, len(payload)) + payload


def render(command: dict, **values) -> bytes:
    """Render a hex `body`, filling each {name} from values or its default."""
    out = bytearray()
    for token in command["body"].split():
        m = PLACEHOLDER.match(token)
        if not m:
            out.append(int(token, 16))
            continue
        name = m.group(1)
        param = command["parameters"][name]
        value = values[name] if name in values else param["default"]
        assert param.get("endianness") == "little", f"{name} must state little-endian"
        out += struct.pack("<" + WIDTH[param["type"]], value)
    return bytes(out)


def sl_string(text: str) -> bytes:
    data = text.encode()
    return struct.pack("<I", len(data)) + data + b"\0" * ((4 - len(data) % 4) % 4)


def unpack_fields(fmt: dict, payload: bytes) -> dict:
    endian = {"little": "<", "big": ">"}
    width = {"uint8": "B", "int8": "b", "uint16": "H", "uint32": "I", "int32": "i"}
    out = {}
    for field in fmt["fields"]:
        code = endian.get(field.get("endianness"), "<") + width[field["type"]]
        raw = struct.unpack_from(code, payload, field["offset"])[0]
        out[field["name"]] = raw * field.get("scale", 1)
    return out


def test_header_is_little_endian_id_code_length():
    layout = PROTOCOL["header"]["layout"]
    assert PROTOCOL["header"]["length"] == 8
    assert [(f["offset"], f["length"], f["endianness"]) for f in layout] == [
        (0, 2, "little"),
        (2, 2, "little"),
        (4, 4, "little"),
    ]


@pytest.mark.parametrize(
    "name, code, payload",
    [
        ("challenge", 14, b""),
        ("ping", 16, b""),
        ("get_version", 8120, b""),
        ("get_pool_status", 12526, struct.pack("<I", 0)),
        ("get_controller_config", 12532, struct.pack("<II", 0, 0)),
        ("get_scg_config", 12572, struct.pack("<I", 0)),
        ("get_pump_status", 12584, struct.pack("<II", 0, 0)),
        ("get_chemistry", 12592, struct.pack("<I", 0)),
        ("add_client", 12522, struct.pack("<II", 0, 49151)),
        ("remove_client", 12524, struct.pack("<II", 0, 49151)),
    ],
)
def test_parameterless_frames_match_the_header_rule(name, code, payload):
    assert render(COMMANDS[name]) == frame(0, code, payload)


def test_login_frame_is_the_44_byte_local_login():
    payload = (
        struct.pack("<II", 348, 0)
        + sl_string("Android")
        + struct.pack("<I", 16)
        + bytes(16)
        + struct.pack("<I", 2)
    )
    assert len(payload) == 44
    assert render(COMMANDS["login"]) == frame(0, 27, payload)


def test_message_id_lands_in_the_first_two_bytes():
    assert render(COMMANDS["ping"], message_id=0x1234)[:4] == bytes([0x34, 0x12, 0x10, 0x00])


def test_connect_string_is_unframed_ascii():
    body = bytes.fromhex(COMMANDS["connect_string"]["body"])
    assert body == b"CONNECTSERVERHOST\r\n\r\n"
    assert bytes.fromhex(PROTOCOL["connect_string"]["hex"]) == body
    assert COMMANDS["connect_string"]["response"]["expected"] is False


def test_write_frames():
    assert render(COMMANDS["set_circuit"], circuit_id=505, state=1) == frame(
        0, 12530, struct.pack("<III", 0, 505, 1)
    )
    assert render(COMMANDS["set_pool_circuit"], state=0) == frame(
        0, 12530, struct.pack("<III", 0, 505, 0)
    )
    assert render(COMMANDS["set_spa_circuit"], state=1) == frame(
        0, 12530, struct.pack("<III", 0, 500, 1)
    )
    assert render(COMMANDS["set_heat_setpoint"], body=1, temperature=102) == frame(
        0, 12528, struct.pack("<III", 0, 1, 102)
    )
    assert render(COMMANDS["set_pool_heat_setpoint"], temperature=84) == frame(
        0, 12528, struct.pack("<III", 0, 0, 84)
    )
    assert render(COMMANDS["set_spa_heat_setpoint"], temperature=100) == frame(
        0, 12528, struct.pack("<III", 0, 1, 100)
    )
    assert render(COMMANDS["set_heat_mode"], body=0, mode=3) == frame(
        0, 12538, struct.pack("<III", 0, 0, 3)
    )
    assert render(COMMANDS["set_spa_heat_mode"], mode=0) == frame(
        0, 12538, struct.pack("<III", 0, 1, 0)
    )
    assert render(
        COMMANDS["set_scg_config"],
        pool_output=50,
        spa_output=20,
        super_chlorinate=0,
        super_chlorinate_hours=0,
    ) == frame(0, 12576, struct.pack("<5I", 0, 50, 20, 0, 0))
    assert render(
        COMMANDS["set_chem_data"],
        ph_setpoint=750,
        orp_setpoint=700,
        calcium_hardness=300,
        total_alkalinity=90,
        cyanuric_acid=40,
        salt_tds=1000,
    ) == frame(0, 12594, struct.pack("<7I", 0, 750, 700, 300, 90, 40, 1000))
    assert render(COMMANDS["set_color_lights"], light_command=5) == frame(
        0, 12556, struct.pack("<II", 0, 5)
    )


def test_every_equipment_write_is_advanced_with_a_reason():
    writes = [
        "set_circuit",
        "set_pool_circuit",
        "set_spa_circuit",
        "set_heat_setpoint",
        "set_pool_heat_setpoint",
        "set_spa_heat_setpoint",
        "set_heat_mode",
        "set_pool_heat_mode",
        "set_spa_heat_mode",
        "set_scg_config",
        "set_chem_data",
    ]
    for name in writes:
        assert COMMANDS[name].get("advanced") is True, name
        assert COMMANDS[name]["advanced_reason"].strip(), name
    for name, command in COMMANDS.items():
        if name.startswith("get_") or name in {"challenge", "login", "ping"}:
            assert not command.get("advanced"), name
    advisory = SPEC["device"]["safety_advisory"]
    assert advisory["severity"] == "warning"
    assert "chlorine" in advisory["summary"] and "heater" in advisory["summary"]


def test_heat_off_is_a_fixed_one_tap_frame():
    # Turning heating off is the way back from every heat write, so it carries no flag.
    for name, body in (("pool_heat_off", 0), ("spa_heat_off", 1)):
        command = COMMANDS[name]
        assert set(command["parameters"]) == {"message_id"}, name
        assert not command.get("advanced"), name
        assert render(command) == frame(0, 12538, struct.pack("<III", 0, body, 0)), name
        assert render(command) == render(COMMANDS["set_heat_mode"], body=body, mode=0), name


def test_discovery_requires_the_pentair_name():
    method = SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]
    conditions = {m["source"]: m for m in method["response_match"]}
    name = conditions["binary:gateway_name"]
    assert name["match"] == "prefix" and name["value"] == "Pentair:"
    reply = bytes.fromhex(PROTOCOL["discovery"]["synthetic_reply_hex"])
    assert reply[12:].rstrip(b"\0").decode().startswith(name["value"])


def test_discovery_reply_decodes():
    disc = PROTOCOL["discovery"]
    probe = SPEC["device"]["discovery"]["methods"][0]["udp_broadcast"]
    assert bytes.fromhex(probe["probe_hex"]) == bytes.fromhex(disc["probe_hex"]) == bytes(
        [1, 0, 0, 0, 0, 0, 0, 0]
    )
    assert probe["port"] == 1444
    reply = bytes.fromhex(disc["synthetic_reply_hex"])
    assert reply == bytes.fromhex(FORMATS["DiscoveryReply"]["example"])
    assert len(reply) == 40
    check, a, b, c, d, port, gtype, gsub = struct.unpack_from("<I4BHBB", reply, 0)
    name = reply[12:].rstrip(b"\0").decode()
    expected = disc["synthetic_reply_expected"]
    assert check == 2
    assert f"{a}.{b}.{c}.{d}" == expected["address"]
    assert (port, gtype, gsub, name) == (
        expected["port"],
        expected["gateway_type"],
        expected["gateway_subtype"],
        expected["gateway_name"],
    )


def test_string_encoding_example():
    example = PROTOCOL["strings"]["example"]
    assert sl_string(example["text"]) == bytes.fromhex(example["hex"])


def test_pool_status_reply_fixed_fields_and_walked_tail():
    fmt = FORMATS["PoolStatusReply"]
    payload = bytes.fromhex(fmt["example"])
    f = unpack_fields(fmt, payload)
    assert f["controller_state"] == 1
    assert f["air_temperature"] == 78
    assert f["body_count"] == 2
    assert (f["body0_type"], f["body0_temperature"], f["body0_heat_setpoint"]) == (0, 82, 84)
    assert f["body0_heat_mode"] == 3
    assert (f["body1_type"], f["body1_temperature"], f["body1_heat_state"]) == (1, 80, 2)
    assert f["body1_heat_setpoint"] == 102
    assert f["circuit_count"] == 2
    # Walk the variable tail exactly as parse_rules describe it.
    offset = 20 + 24 * f["body_count"] + 4
    circuits = {}
    for _ in range(f["circuit_count"]):
        cid, state = struct.unpack_from("<II", payload, offset)
        circuits[cid] = state
        offset += 12
    assert circuits == {500: 0, 505: 1}
    ph, orp, sat, salt, ph_tank, orp_tank, alert = struct.unpack_from("<7i", payload, offset)
    assert offset + 28 == len(payload)
    assert (ph / 100, orp, sat / 100, salt * 50) == (7.48, 710, -0.12, 3200)
    assert (ph_tank, orp_tank, alert) == (4, 5, 0)


def test_scg_config_reply():
    fmt = FORMATS["ScgConfigReply"]
    payload = bytes.fromhex(fmt["example"])
    assert len(payload) == 28
    f = unpack_fields(fmt, payload)
    assert f["present"] == 1 and f["status"] & 0x01
    assert (f["pool_output"], f["spa_output"], f["salt"]) == (50, 20, 3200)
    assert f["flags"] & 0x01 == 0


def test_pump_status_reply():
    fmt = FORMATS["PumpStatusReply"]
    payload = bytes.fromhex(fmt["example"])
    assert len(payload) == 28 + 8 * 12
    f = unpack_fields(fmt, payload)
    assert (f["pump_type"], f["pump_state"], f["watts"], f["rpm"], f["gpm"]) == (
        2,
        1,
        1150,
        2750,
        255,
    )
    assert (f["preset0_device_id"], f["preset0_setpoint"], f["preset0_is_rpm"]) == (6, 2750, 1)


def test_chemistry_reply_is_big_endian_after_the_length_word():
    fmt = FORMATS["ChemistryReply"]
    payload = bytes.fromhex(fmt["example"])
    assert len(payload) == 47
    f = unpack_fields(fmt, payload)
    assert f["length_word"] == 47
    assert round(f["ph"], 2) == 7.48 and round(f["ph_setpoint"], 2) == 7.5
    assert (f["orp"], f["orp_setpoint"]) == (710, 700)
    # The same bytes read little-endian give nonsense, which is the trap.
    assert struct.unpack_from("<H", payload, 5)[0] != 748
    assert (f["ph_last_dose_time"], f["ph_last_dose_volume"]) == (120, 35)
    assert (f["ph_supply_level"], f["orp_supply_level"]) == (4, 5)
    assert round(f["saturation_index"], 2) == -0.12
    assert (f["calcium_hardness"], f["cyanuric_acid"], f["total_alkalinity"]) == (300, 40, 90)
    assert f["salt_tds"] == 1000
    assert f["probe_water_temperature"] == 82
    assert (f["alarms"], f["alerts"]) == (0, 0)
    assert (f["dose_flags"] & 0x30) >> 4 == 2 and (f["dose_flags"] & 0xC0) >> 6 == 2
    assert (f["firmware_major"], f["firmware_minor"]) == (1, 8)


def test_no_real_identifiers_in_vectors():
    text = (ROOT / "device-specs/devices/pentair-screenlogic.yaml").read_text(encoding="utf-8")
    for address in re.findall(r"\b192\.168\.\d+\.\d+\b", text):
        last = int(address.rsplit(".", 1)[1])
        assert address.startswith("192.168.1.") and 50 <= last <= 59, address
    # Only the OUI and the placeholder tail appear as MAC text.
    for mac in re.findall(r"00-C0-33-([0-9A-F]{2}-[0-9A-F]{2}-[0-9A-F]{2})", text):
        assert mac == "DD-EE-FF", mac


def test_setpoint_bounds_come_from_the_controller_configuration():
    """A Celsius panel takes 28 or 38; a fixed Fahrenheit range would refuse
    them, so the setpoint commands carry no min/max and the bounds are read
    per body from the controller configuration, in the panel's own unit."""
    bounds = SPEC["protocol_details"]["screenlogic_protocol"]["setpoint_bounds"]
    config_fields = {f["name"] for f in SPEC["payload_formats"]["ControllerConfigReply"]["fields"]}
    assert bounds["unit_reference"].split(".")[1] in config_fields
    for body in ("0", "1"):
        for edge in ("min", "max"):
            message, field = bounds["by_body"][body][edge].split(".")
            assert message == "ControllerConfigReply" and field in config_fields
    for name in bounds["commands"]:
        temperature = SPEC["commands"][name]["parameters"]["temperature"]
        assert "min" not in temperature and "max" not in temperature, name
        assert temperature["unit_reference"] == bounds["unit_reference"], name
