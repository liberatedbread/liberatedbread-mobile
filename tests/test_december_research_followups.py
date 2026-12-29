# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Worked examples for the Anova oven, NETGEAR, Meshtastic and Arlo specs."""

from __future__ import annotations

import json
import re
import struct
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest
import yaml

DEVICES = Path(__file__).resolve().parent.parent / "device-specs" / "devices"


def load(stem: str) -> dict:
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def fill(text: str, values: dict) -> str:
    """Replace {name} holes, and only the holes that were given a value."""
    return re.sub(r"\{(\w+)\}", lambda m: str(values.get(m.group(1), m.group(0))), text)


def dig(node, path: str):
    for key in path.split("."):
        node = node[key]
    return node


# Anova Precision Oven

ANOVA_IDS = {"anova_token": "anova-example", "cooker_id": "example-oven", "request_id": "request-1"}


def anova_message(spec: dict, name: str, **values) -> dict:
    command = spec["commands"][name]
    if "body" in command:
        return json.loads(fill(command["body"], ANOVA_IDS | values))
    channels = spec["websocket"]["channels"]
    default = next(c["name"] for c in channels if c.get("default"))
    channel = next(c for c in channels if c["name"] == command.get("channel", default))

    def build(node):
        if isinstance(node, dict):
            return {k: build(v) for k, v in node.items()}
        if node == "{arguments}":
            return command["arguments"]
        return fill(node, ANOVA_IDS | {"action": command["action"]})

    return build(channel["frame"])


def test_anova_address():
    connect = load("anova-precision-oven")["websocket"]["connect"]
    assert connect["scheme"] == "wss"
    assert fill(connect["path"], ANOVA_IDS) == "/?token=anova-example&supportedAccessories=APO"


def test_anova_stop_and_unit():
    spec = load("anova-precision-oven")
    assert anova_message(spec, "stop") == {
        "command": "CMD_APO_STOP", "requestId": "request-1",
        "payload": {"id": "example-oven", "type": "CMD_APO_STOP"},
    }
    assert anova_message(spec, "set_unit_celsius")["payload"] == {
        "id": "example-oven", "type": "CMD_APO_SET_TEMPERATURE_UNIT", "payload": {"temperatureUnit": "C"},
    }


@pytest.mark.parametrize("name", ["start_v1", "start_v2"])
def test_anova_start(name):
    spec = load("anova-precision-oven")
    command = spec["commands"][name]
    assert command["advanced"] and command["advanced_reason"]
    message = anova_message(
        spec, name, cook_id="c", stage_id="s", stage_id_1="s1", stage_id_2="s2", celsius=176.67, fahrenheit=350
    )
    assert "{" not in json.dumps(message).replace('{"', "").replace("{}", "")
    cook = message["payload"]["payload"]
    step = cook["stages"][-1]["do"] if name == "start_v2" else cook["stages"][-1]
    assert step["type"] == "cook"
    assert step["temperatureBulbs"]["dry"]["setpoint"]["celsius"] == 176.67
    on = [e["on"] for e in step["heatingElements"].values()]
    assert any(on) and not all(on)


def test_anova_v1_carries_both_units_and_v2_names_the_oven():
    spec = load("anova-precision-oven")
    v1 = anova_message(spec, "start_v1", celsius=176.67, fahrenheit=350)["payload"]["payload"]
    assert [s["type"] for s in v1["stages"]] == ["preheat", "cook"]
    assert all(
        s["temperatureBulbs"]["dry"]["setpoint"] == {"celsius": 176.67, "fahrenheit": 350} for s in v1["stages"]
    )
    v2 = anova_message(spec, "start_v2", celsius=200)["payload"]["payload"]
    assert (v2["type"], v2["cookerId"]) == ("oven_v2", "example-oven")


def test_anova_state():
    fmt = load("anova-precision-oven")["payload_formats"]["EVENT_APO_STATE"]
    message = json.loads(fmt["example"])
    paths = {f["name"] for f in fmt["fields"]}
    expected = {
        "payload.state.nodes.temperatureBulbs.dry.current.celsius": 24.36,
        "payload.state.nodes.temperatureBulbs.dry.setpoint.celsius": 58.33,
        "payload.state.nodes.steamGenerators.relativeHumidity.current": 100,
        "payload.state.systemInfo.firmwareVersion": "2.1.7",
        "payload.state.state.mode": "idle",
    }
    assert expected.keys() <= paths
    assert {p: dig(message, p) for p in expected} == expected
    # The probe reading is absent while the probe is unplugged; every other field is there.
    absent = {"payload.state.nodes.temperatureProbe.current.celsius"}
    for path in paths - absent:
        dig(message, path)


# NETGEAR


def local(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def soap(spec: dict, name: str, **values) -> tuple[str, ET.Element]:
    command, common = spec["commands"][name], spec["soap_common"]
    arguments = "".join(f"<{k}>{fill(v, values)}</{k}>\n" for k, v in command["arguments"].items())
    parts = {"service": command["service"], "action": command["action"], "arguments": arguments}
    root = ET.fromstring(fill(common["envelope"], parts).encode())
    return fill(common["headers"]["SOAPAction"], parts), root


def test_netgear_request_matches_the_recorded_one():
    header, root = soap(load("netgear-soap-routers"), "get_attached_devices")
    assert header == "urn:NETGEAR-ROUTER:service:DeviceInfo:1#GetAttachDevice"
    assert root.findtext(".//SessionID") == "A7D88AE69687E58D9A00"
    assert root.find(".//{urn:NETGEAR-ROUTER:service:DeviceInfo:1}GetAttachDevice") is not None


def test_netgear_arguments():
    spec = load("netgear-soap-routers")
    _, root = soap(spec, "set_device_access", access="Block", mac="aa:bb:cc:dd:ee:ff")
    assert root.findtext(".//NewAllowOrBlock") == "Block"
    assert root.findtext(".//NewMACAddress") == "aa:bb:cc:dd:ee:ff"
    header, _ = soap(spec, "login_v1", username="admin", password="example")
    assert header == "urn:NETGEAR-ROUTER:service:ParentalControl:1#Authenticate"


def test_netgear_reply_with_the_misspelled_namespace():
    spec = load("netgear-soap-routers")
    reply = """<e:Envelope xmlns:e="http://schemas.xmlsoap.org/soap/envelope/"><e:Body>
      <m:AuthenticateResponse xmlns:m="urn:NETGEAT-ROUTER:service:ParentalControl:1"/>
      <ResponseCode>000</ResponseCode></e:Body></e:Envelope>"""
    found = {local(e.tag): e.text for e in ET.fromstring(reply).iter()}
    assert "AuthenticateResponse" in found
    assert spec["payload_formats"]["ResponseCode"]["values"][found["ResponseCode"]].startswith("Done")


def test_netgear_attached_devices():
    fmt = load("netgear-soap-routers")["payload_formats"]["NewAttachDevice"]
    count, *entries = fmt["example"].split("@")
    names = {f["index"]: f["name"] for f in fmt["fields"]}
    devices = [{names[i]: v for i, v in enumerate(e.split(fmt["delimiter"]))} for e in entries]
    assert int(count) == len(devices) == 2
    assert devices[0]["connection"] == "wireless"
    assert (devices[0]["link_rate"], devices[0]["signal"]) == ("72", "88")
    assert (devices[1]["link_rate"], devices[1]["signal"]) == ("", "100")
    assert "access" not in devices[0]


# Meshtastic


def varint(n: int) -> bytes:
    out = bytearray()
    while n > 0x7F:
        out.append(n & 0x7F | 0x80)
        n >>= 7
    return bytes([*out, n])


def pb(messages: dict, message: str, field: str, value) -> bytes:
    """Encode one field, taking its number and type from the spec's table."""
    number, kind = next(
        (n, re.search(r"\((\w+)", d).group(1)) for n, d in messages[message].items() if d.split(" ")[0] == field
    )
    if kind == "fixed32":
        return varint(number << 3 | 5) + struct.pack("<I", value)
    if isinstance(value, bytes):
        return varint(number << 3 | 2) + varint(len(value)) + value
    return varint(number << 3) + varint(int(value))


def meshtastic_commands(spec: dict) -> dict:
    return next(c for c in spec["services"][0]["characteristics"] if "commands" in c)["commands"]


def test_meshtastic_commands_match_the_field_table():
    spec = load("meshtastic-radio")
    commands, messages = meshtastic_commands(spec), spec["protocol_details"]["messages"]
    state = bytes(7 if part == "{nonce}" else part for part in commands["request_state"]["template"])
    assert state == pb(messages, "ToRadio", "want_config_id", 7)
    assert bytes(commands["disconnect"]["value"]) == pb(messages, "ToRadio", "disconnect", True)
    assert bytes(commands["heartbeat"]["value"]) == pb(messages, "ToRadio", "heartbeat", b"")


def test_meshtastic_text_message():
    details = load("meshtastic-radio")["protocol_details"]
    messages = details["messages"]
    text = next(n for n, name in details["portnums"].items() if name.startswith("Text"))
    data = pb(messages, "Data", "portnum", text) + pb(messages, "Data", "payload", b"hi")
    packet = pb(messages, "MeshPacket", "to", details["broadcast_address"]) + pb(messages, "MeshPacket", "decoded", data)
    assert pb(messages, "ToRadio", "packet", packet).hex() == details["text_example"]["to_radio_hex"]


def test_meshtastic_stream_frame():
    details = load("meshtastic-radio")["protocol_details"]
    payload = pb(details["messages"], "ToRadio", "want_config_id", 1)
    frame = bytes.fromhex("94c3") + struct.pack(">H", len(payload)) + payload
    assert frame.hex() == details["stream_transport"]["example_hex"]


# Arlo


def arlo_unframe(data: str) -> dict:
    head, body = data.split(" ", 1)
    assert head.startswith("L:") and int(head[2:]) == len(body)
    return json.loads(body)


def test_arlo_frame():
    spec = load("arlo-pro-base-station-cameras")
    body = fill(spec["commands"]["get_status"]["body"], {"id": 19})
    assert f"L:{len(body)} {body}" == spec["payload_formats"]["frame"]["example"]
    assert arlo_unframe(spec["payload_formats"]["frame"]["example"]) == {"Type": "statusRequest", "ID": 19}


def test_arlo_commands():
    commands = load("arlo-pro-base-station-cameras")["commands"]
    values = {"id": 3, "enabled": "false", "resolution": "1080p", "bitrate": 1250, "seconds": 1700000000}
    sent = {name: json.loads(fill(c["body"], values)) for name, c in commands.items()}
    assert sent["arm"]["SetValues"]["PIRTargetState"] == "Armed"
    assert sent["disarm"]["SetValues"]["PIRTargetState"] == "Disarmed"
    assert sent["set_microphone"]["SetValues"] == {"AudioMicEnable": False}
    assert sent["set_video"]["SetValues"] == {"VideoOutputResolution": "1080p", "VideoTargetBitrate": 1250}
    assert all(message["ID"] == 3 for message in sent.values())


def test_arlo_messages_from_the_camera():
    formats = load("arlo-pro-base-station-cameras")["payload_formats"]
    alert = json.loads(formats["alert"]["example"])
    assert formats["alert"]["values"][alert["AlertType"]] == "Motion"
    assert dig(alert, "PIRMotion.Triggered") is True
    status = json.loads(formats["status"]["example"])
    assert all(f["name"] in status for f in formats["status"]["fields"])
    assert json.loads(formats["acknowledgement"]["example"])["Response"] == "Ack"


# Sengled plug, in the Bluetooth Mesh spec


@pytest.mark.parametrize(
    ("parameters", "watts"),
    [("557b000000", 12.3), ("55017b00000000" + "00" * 8, 12.3), ("5500000000", 0.0)],
)
def test_sengled_plug_power(parameters, watts):
    status = load("bluetooth-mesh-light")["protocol_details"]["sengled_plug_power"]["status"]
    data = bytes.fromhex(parameters)
    assert data[0] == status["first_byte"]
    exact, other = status["layouts"]
    layout = exact if len(data) == exact["total_length"] else other
    raw = data[layout["power_offset"]:][: layout["power_length"]]
    assert int.from_bytes(raw, status["endianness"]) * status["scale"] == pytest.approx(watts)
