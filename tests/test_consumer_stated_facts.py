# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Holds specs to facts a consumer once had to work out from their prose.

Each test acts as a client that has the YAML and nothing else: it builds the
packet, reads the reply or judges the advertisement the spec describes, with
no byte offset or constant of its own except the expected answer.
"""

from __future__ import annotations

import json
import re
import zlib
from pathlib import Path

import pytest

from catalogue import catalogue

ROOT = Path(__file__).resolve().parents[1]
CATALOGUE = catalogue()

HEX_TOKEN = re.compile(r"^(?:[0-9A-Fa-f]{2}|\{(\w+)\})$")

# A udp_broadcast spec with no `lan_protocols` token cannot be matched back to
# what answered it. These have a reason not to state one.
NO_TOKEN = {
    "eufymake-e1": "a P2P probe nobody has seen answered",
    "furbo-dog-camera": "a P2P probe nobody has seen answered",
    "synology-diskstation": "no probe is established, so nothing can answer it",
    "unifi-protect-camera": "answers the probe ubiquiti-unifi-device owns, which carries the token",
    "petlibro-lite-feeders": "a generic Tuya beacon; no PETLIBRO-specific reply distinguishes it, so it does not claim the shared tuya-udp token",
}


def methods(spec, kind):
    discovery = spec["device"].get("discovery") or {}
    return [m[kind] for m in discovery.get("methods", []) if m["type"] == kind]


def ble_commands(spec):
    return {
        name: (characteristic, command)
        for service in spec.get("services", [])
        for characteristic in service.get("characteristics", [])
        for name, command in (characteristic.get("commands") or {}).items()
    }


def fill(template, **values):
    out = b""
    for item in template:
        if isinstance(item, int):
            out += bytes([item])
        else:
            value = values[item.strip("{}")]
            out += bytes([value]) if isinstance(value, int) else value
    return out


def hex_body(command, **values):
    assert command["body_encoding"] == "hex"
    parameters = command.get("parameters", {})
    out = b""
    for token in command["body"].split():
        name = HEX_TOKEN.match(token)[1]
        if name is None:
            out += bytes.fromhex(token)
        elif name in values:
            out += bytes([values[name]])
        elif "default" in parameters[name]:
            out += bytes([parameters[name]["default"]])
        else:
            assert name == "checksum", f"nothing says what {name} is"
            out += bytes([sum(out) & 0xFF])
    return out


def decode(fields, frame):
    out = {}
    for field in fields:
        raw = int.from_bytes(frame[field["offset"] :][: field["length"]], field.get("endianness", "big"))
        out[field["name"]] = raw & field["mask"] if "mask" in field else raw
    return out


def read_state(entity, reading):
    """The entity's roles, each looked up by the name its mapping gives."""
    mapping = dict(entity["state_mapping"])
    on_value = mapping.pop("on_value")
    state = {role: reading[name] for role, name in mapping.items()}
    state["is_on"] = state["is_on"] == on_value
    return state


# --- Top-level command bodies ------------------------------------------------


def test_a_body_written_in_hex_says_so():
    for name, spec in CATALOGUE.items():
        for command_name, command in (spec.get("commands") or {}).items():
            tokens = str(command.get("body", "")).split()
            looks_hex = len(tokens) > 1 and all(HEX_TOKEN.match(t) for t in tokens)
            declared = command.get("body_encoding") == "hex"
            assert looks_hex == declared, f"{name} {command_name}: body {command.get('body')!r}"


PLACEHOLDER = re.compile(r"\{[A-Za-z_]\w*\}")


def test_a_json_body_is_a_document_that_nothing_wraps():
    declared = set()
    for name, spec in CATALOGUE.items():
        for command_name, command in (spec.get("commands") or {}).items():
            if command.get("body_encoding") != "json":
                continue
            declared.add(name)
            assert "protocol_handler" not in spec, name
            assert "encryption" not in spec, name
            blanks = {b[1:-1] for b in PLACEHOLDER.findall(command["body"])}
            assert blanks == set(command.get("parameters") or {}), f"{name} {command_name}"
            assert isinstance(json.loads(PLACEHOLDER.sub("0", command["body"])), dict | list)
    assert declared == {
        "anova-precision-oven", "dometic-cfx3-cooler", "ecovacs-deebot-setup", "elegoo-sdcp-printer",
        "flashforge-3d-printers", "gardena-smart-gateway", "intex-spa", "jibo-robot",
        "norman-shadeauto-hub", "qolsys-iq-panel", "sengled-wifi-bulb", "sony-alpha-camera",
        "thingino-cameras", "wiz-wifi-light",
    }


def test_every_sengled_and_wiz_command_says_its_body_is_json():
    for name in ("sengled-wifi-bulb", "wiz-wifi-light"):
        for command_name, command in CATALOGUE[name]["commands"].items():
            assert command["body_encoding"] == "json", f"{name} {command_name}"


def test_magic_home_bodies_carry_their_own_checksum():
    commands = CATALOGUE["magic-home-zengge-wifi"]["commands"]
    for name in ("turn_on", "turn_off", "query_state"):
        body = hex_body(commands[name])
        assert body[-1] == sum(body[:-1]) & 0xFF, name
    assert hex_body(commands["set_color"], red=255, green=128, blue=0) == bytes.fromhex("31 ff 80 00 00 f0 0f af")


@pytest.mark.parametrize(
    ("stem", "command", "frame", "expected"),
    [
        (
            "magic-home-zengge-wifi",
            "query_state",
            # flux_led's own example, its checksum byte included.
            "81 25 23 61 21 06 38 05 06 f9 01 00 0f 9d",
            {"is_on": True, "red": 0x38, "green": 5, "blue": 6},
        ),
        (
            "magic-home-zengge-wifi",
            "query_state",
            "81 33 24 61 03 10 01 02 03 00 0a 00 f0",
            {"is_on": False, "red": 1, "green": 2, "blue": 3},
        ),
        (
            "led-shop-sp108e",
            "sync_state",
            "38 01 d3 32 80 02 00 01 00 96 ff 80 00 03 00 40 83",
            {"is_on": True, "brightness": 128, "red": 255, "green": 128, "blue": 0, "effect": 0xD3},
        ),
    ],
)
def test_a_binary_state_reply_reads_into_the_entity(stem, command, frame, expected):
    spec = CATALOGUE[stem]
    response = spec["commands"][command]["response"]
    frame = bytes.fromhex(frame)
    names = [field["name"] for field in response["format"]]
    if "checksum" in names:
        frame = frame if len(frame) == response["length"] else frame + bytes([sum(frame) & 0xFF])
        assert frame[-1] == sum(frame[:-1]) & 0xFF
    assert len(frame) == response["length"]
    assert frame.hex().startswith(response["prefix"])
    # The fields cover the frame with no gap and no overlap.
    covered = [i for f in response["format"] for i in range(f["offset"], f["offset"] + f["length"])]
    assert covered == list(range(response["length"]))
    entity = next(e for e in spec["entities"] if e.get("state_command") == command)
    assert read_state(entity, decode(response["format"], frame)) == expected


# --- JSON replies ------------------------------------------------------------


@pytest.mark.parametrize("stem", ["yeelight-wifi", "yeelight-cube-lamp"])
def test_a_positional_reply_is_named_in_the_order_it_was_asked_for(stem):
    spec = CATALOGUE[stem]
    entity = next(e for e in spec["entities"] if e.get("state_command"))
    command = spec["commands"][entity["state_command"]]
    names = [entry["name"] for entry in command["returns"]]
    assert names == json.loads(command["body"])["params"]
    reply = {"id": 1, "result": [f"value of {name}" for name in names]}
    reading = dict(zip(names, reply[command["returns_from"]], strict=True))
    for role, name in entity["state_mapping"].items():
        if role not in ("on_value", "off_value"):
            assert reading[name] == f"value of {name}"


def dig(document, path):
    for key in path.split("."):
        document = document.get(key) if isinstance(document, dict) else None
    return document


def test_a_sengled_bulb_is_on_when_any_channel_is_lit():
    spec = CATALOGUE["sengled-wifi-bulb"]
    entity = next(e for e in spec["entities"] if e["platform"] == "light")
    mapping = entity["state_mapping"]

    def is_on(reply):
        return any(dig(reply, path) == mapping["on_value"] for path in mapping["is_on_any"])

    assert is_on({"result": {"W": {"freq": 0}}})
    assert not is_on({"result": {"W": {"freq": 1}}})
    assert is_on({"result": {"R": {"freq": 1}, "G": {"freq": 0}, "B": {"freq": 1}}})
    # A channel the bulb does not have is not a channel that is lit.
    assert not is_on({"result": {"R": {"freq": 1}, "G": {"freq": 1}, "B": {"freq": 1}}})
    brightness = mapping["brightness"]
    assert brightness["command"] in spec["commands"]
    assert dig({"result": {"brightness": 40}}, brightness["path"]) == 40


# --- Discovery ---------------------------------------------------------------


def test_a_udp_probe_has_a_token_or_a_reason_not_to():
    without = {
        name
        for name, spec in CATALOGUE.items()
        if methods(spec, "udp_broadcast") and not (spec["device"].get("identification") or {}).get("lan_protocols")
    }
    assert without == set(NO_TOKEN)


def field(probe, reply, source):
    dialect, index = source.split(":")
    assert dialect in ("csv", "field")
    if "enclosure" in probe:
        opening, closing = probe["enclosure"]
        assert reply[0] == opening and reply[-1] == closing
        reply = reply[1:-1]
    return reply.split(probe["delimiter"])[int(index)]


def claims(probe, reply):
    test = {"exact": lambda v, w: v == w, "regex": lambda v, w: bool(re.search(w, v))}
    return all(
        test[condition["match"]](field(probe, reply, condition["source"]), condition["value"])
        for condition in probe["response_match"]
    )


def test_one_hi_flying_reply_is_claimed_by_one_spec():
    zengge = methods(CATALOGUE["magic-home-zengge-wifi"], "udp_broadcast")[0]
    milight = methods(CATALOGUE["limitlessled-milight-bridge"], "udp_broadcast")[0]
    assert zengge["probe_hex"].lower() == milight["probe_hex"].lower()
    assert bytes.fromhex(zengge["probe_hex"]) == b"HF-A11ASSISTHREAD"
    for module, owner in (
        ("AK001-ZJ2145", zengge),
        ("HF-LPB100-ZJ200", zengge),
        ("HF-A11-ZJ002", zengge),
        ("HF-LPB130", milight),
        ("HF-LPB100", milight),
    ):
        reply = f"192.0.2.40,001122334455,{module}"
        assert [claims(p, reply) for p in (zengge, milight)] == [owner is zengge, owner is milight], module
        source = owner["identity_mapping"]["stable_keys"][0]["source"]
        assert field(owner, reply, source) == "001122334455"


def test_a_senseme_reply_splits_and_names_its_model():
    spec = CATALOGUE["big-ass-fans-senseme"]
    probe = methods(spec, "udp_broadcast")[0]
    reply = spec["payload_formats"]["DiscoveryReply"]["example"]
    assert claims(probe, reply)
    assert field(probe, reply, probe["identity_mapping"]["stable_keys"][0]["source"]).count(":") == 5
    found = []
    for variant in spec["device"]["variants"]:
        state_probe = variant["identification"]["state_probe"]
        ((key, wanted),) = state_probe["value_contains"].items()
        assert f";{key};" in spec["commands"][state_probe["command"]]["body"]
        if wanted in reply.partition(f";{key};")[2]:
            found.append(variant["model"])
    assert found == ["Haiku SenseME fan"]


def test_aqara_whois_fills_from_the_socket_it_is_sent_on():
    probe = methods(CATALOGUE["aqara-hub"], "udp_broadcast")[0]
    sent = probe["probe_template"].replace("{local_ip}", "192.0.2.7").replace("{listen_port}", "40000")
    assert json.loads(sent) == {"command": "whois", "address": "192.0.2.7", "port": "40000"}
    assert probe["multicast_group"] == "230.0.0.1"


# --- LOY SPACE panels --------------------------------------------------------

LOY = ("autobaba-led-backpack", "nyan-bt-image-controller", "led-space")


def popled_frame(packet, sequence):
    head = b"\xaa\x55\xff\xff" + (len(packet) + 4).to_bytes(2, "little") + sequence.to_bytes(2, "little") + packet
    return head + sum(head).to_bytes(2, "little")


@pytest.mark.parametrize("stem", LOY)
def test_loy_power_states_the_power(stem):
    spec = CATALOGUE[stem]
    commands = ble_commands(spec)
    characteristic, on = commands["turn_on"]
    assert characteristic["framing"]["scheme"] == "popled_frame"
    template = commands["power_toggle"][1]["template"]
    assert bytes(on["value"]) == fill(template, state=1)
    assert bytes(commands["turn_off"][1]["value"]) == fill(template, state=0)
    light = next(e for e in spec["entities"] if e["platform"] == "light")
    assert light["commands"]["turn_on"] == "turn_on"
    assert light["commands"]["turn_off"] == "turn_off"
    # Only the unit that was measured may say confirmed.
    assert (on["verification"] == "confirmed") == (stem == "autobaba-led-backpack")
    assert commands["delete_all_programs"][1]["advanced"] is True
    assert commands["delete_all_programs"][1]["advanced_reason"]


def test_the_led_space_probe_is_its_own_query_framed():
    spec = CATALOGUE["led-space"]
    query = bytes.fromhex(CATALOGUE["autobaba-led-backpack"]["protocol_details"]["power_and_brightness_readback"]["get_power"]["query_body_hex"])
    assert query == bytes(ble_commands(spec)["get_power_state"][1]["value"])
    frame = popled_frame(bytes.fromhex("c1 03 0a 00"), 1)
    probe = methods(spec, "udp_broadcast")[0]
    assert bytes.fromhex(probe["probe_hex"]) == frame


# --- Other panels ------------------------------------------------------------


def test_coolledx_frame_vector():
    framing = CATALOGUE["coolledx-led-sign"]["protocol_details"]["framing"]
    payload = bytes.fromhex(framing["test_vector"]["payload_hex"])
    escape = {int(k, 16): bytes.fromhex(v) for k, v in framing["escape"].items()}
    body = b"".join(escape.get(b, bytes([b])) for b in len(payload).to_bytes(2, "big") + payload)
    assert b"\x01" + body + b"\x03" == bytes.fromhex(framing["test_vector"]["frame_hex"])


def test_ipixel_window_vector():
    upload = CATALOGUE["ipixel-color-led-panel"]["protocol_details"]["windowed_upload"]
    header = {f["name"]: f for f in upload["header"]}
    data = bytes.fromhex(upload["test_vector"]["file_hex"])
    frame = bytes.fromhex(upload["test_vector"]["frame_hex"])

    def at(name):
        f = header[name]
        return frame[f["offset"] :][: f["length"]]

    assert int.from_bytes(at("frame_length"), "little") == len(frame)
    assert at("opcode") == bytes.fromhex(header["opcode"]["hex"]["png"])
    assert at("window") == bytes.fromhex(header["window"]["hex"]["first"])
    assert int.from_bytes(at("file_size"), "little") == len(data)
    assert int.from_bytes(at("file_crc32"), "little") == zlib.crc32(data)
    assert frame[header["data"]["offset"] :] == data


def test_spotled_settings_are_records():
    spec = CATALOGUE["spotled-led-panel"]
    commands = ble_commands(spec)
    for name, values, fields in (("set_brightness", {"brightness": 40}, "28"), ("set_screen_mode", {"mode": 2}, "020000")):
        characteristic, command = commands[name]
        assert characteristic["framing"]["scheme"] == "spotled_record"
        assert fill(command["template"], **values).hex() == fields
    select = next(e for e in spec["entities"] if e["platform"] == "select")
    options = select["state_mapping"]["options"]
    labels = commands["set_screen_mode"][1]["parameters"]["mode"]["labels"]
    assert [options[str(i)] for i in range(len(labels))] == labels


# --- Radios and lamps --------------------------------------------------------


def test_the_mi_light_zone_table_matches_the_commands():
    spec = CATALOGUE["limitlessled-milight-bridge"]
    details = spec["protocol_details"]["limitlessled_protocol"]
    zones = details["zone_command_bytes"]["rgbw"]
    for name in ("turn_on", "turn_off"):
        row = zones[name]
        written = [int(b, 16) for b in re.findall(r"0x([0-9A-F]{2})", spec["commands"][name]["arguments"]["command"])]
        assert written == [row["all"], *row["zones"]], name
    frames = details["rgbw_commands"]
    for name, every, one in (
        ("turn_on", "all_on", "zone_on"),
        ("turn_off", "all_off", "zone_off"),
        ("white", "all_white", "zone_to_white"),
        ("night_mode", "all_nightmode", "zone_nightmode"),
    ):
        assert [int(f[:2], 16) for f in [frames[every], *frames[one]]] == [zones[name]["all"], *zones[name]["zones"]]


CASAMBI = {"casambi-classic-ble": range(5, 10), "casambi-evolution-ble": range(10, 12)}


def casambi_matches(spec, payload):
    hits = set()
    for ble in methods_ble(spec):
        matcher = ble["manufacturer_data"]
        assert matcher["company_id"] == 963 and matcher["match"] == "masked"
        pattern, mask = bytes.fromhex(matcher["pattern"]), bytes.fromhex(matcher["mask"])
        assert len(pattern) == len(mask)
        if len(payload) >= len(mask) and all(p & m == q & m for p, q, m in zip(payload, pattern, mask, strict=False)):
            hits.add(len(mask) - 1)
    return hits


def methods_ble(spec):
    return [m["ble"] for m in spec["device"]["discovery"]["methods"] if m["type"] == "ble_scan"]


def test_casambi_records_separate_the_generations():
    for protocol in range(32):
        # The top three bits are flags and must not matter.
        network = bytes(6) + bytes([0xA0 | protocol])
        unit = bytes(19) + bytes([0x40 | protocol]) + bytes(3)
        for stem, versions in CASAMBI.items():
            spec = CATALOGUE[stem]
            assert casambi_matches(spec, network) == ({6} if protocol in versions else set())
            assert casambi_matches(spec, unit) == ({19} if protocol in versions else set())


def test_the_seeblue_handshake_is_seven_bytes():
    spec = CATALOGUE["seeblue-motorcycle-led"]
    _, command = ble_commands(spec)["post_connect_handshake"]
    size = command["parameters"]["client_id"]
    assert size["min_length"] == size["max_length"] == 6
    assert command["protocol_id"] == 0
    assert fill(command["template"], client_id=bytes(range(1, 7))) == bytes(range(7))
    asked = [s.get("request", {}).get("action") for m in spec["device"]["setup"]["methods"] for s in m.get("steps", [])]
    assert "post_connect_handshake" in asked


def test_foreo_pro_switch_rule():
    spec = CATALOGUE["foreo-peach-2"]
    rule = spec["protocol_details"]["paywall"]["pro_switch_visibility"]
    by_revision = rule["by_software_revision"]
    models = {v["model"] for v in spec["device"]["variants"]}
    assert models == {*rule["always"], *rule["never"], *by_revision["models"]}

    def shown(revision):
        return not re.search(by_revision["hidden_when_matches"], revision.rstrip("\0 \r\n\t"))

    assert [shown(r) for r in ("F.REV.G", "f.rev.a", "F.REV.H", "F.REV.K\0\0")] == [False, False, True, True]


# --- Wi-Fi setup -------------------------------------------------------------


def setup_steps(node):
    """Every step of a setup block, those inside `stages` included."""
    if isinstance(node, dict):
        yield from (s for s in node.get("steps") or [] if isinstance(s, dict))
        for value in node.values():
            yield from setup_steps(value)
    elif isinstance(node, list):
        for value in node:
            yield from setup_steps(value)


def test_a_tagged_setup_step_carries_both_halves():
    tagged = set()
    for name, spec in CATALOGUE.items():
        for step in setup_steps(spec["device"].get("setup")):
            arguments = (step.get("request") or {}).get("arguments") or []
            roles = sorted(a["role"] for a in arguments if "role" in a)
            if roles:
                assert roles == ["passphrase", "ssid"], f"{name}: {step['action'][:60]}"
                tagged.add(name)
    assert tagged == {
        "bgh-smart-control",
        "dyson-air-purifier",
        "fujitsu-fglair",
        "green-mountain-grills",
        "led-shop-sp108e",
        "limitlessled-milight-bridge",
        "magic-home-zengge-wifi",
        "picobrew-picostill",
        "samsung-legacy-ac",
        "sengled-wifi-bulb",
        "tramex-moisture-meters",
        "vector-robot",
        "wemo-devices",
        "wled-controller",
    }
