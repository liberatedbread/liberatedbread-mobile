"""Check every example in the wired serial specs against the rules they state."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs/devices"


def load(stem):
    return yaml.safe_load((DEVICES / f"{stem}.yaml").read_text(encoding="utf-8"))


def messages(stem):
    return {m["name"]: m for m in load(stem)["bus"]["messages"]}


def test_peloton_requests_and_replies():
    expected = {"cadence": 75, "power": 1234, "raw_resistance": 456, "startup_exchange": 15}
    found = messages("peloton-bike-pl01")
    assert set(found) == set(expected) | {"bike_id"}
    assert all(message["writes"] is False for message in found.values())
    for name, value in expected.items():
        for field in ("request", "response"):
            frame = bytes.fromhex(found[name][field])
            assert frame[-1] == 0xF6
            assert frame[-2] == sum(frame[:-2]) & 0xFF, (name, field)
        reply = bytes.fromhex(found[name]["response"])
        request = bytes.fromhex(found[name]["request"])
        # The start-up reply repeats the request's start byte (fe), not its code (00).
        assert reply[1] == request[0 if name == "startup_exchange" else 1]
        assert len(reply) == reply[2] + 5
        assert int(reply[3 : 3 + reply[2]][::-1]) == value


def test_peloton_bike_id_is_masked_and_binary():
    message = messages("peloton-bike-pl01")["bike_id"]
    assert bytes.fromhex(message["request"]) == bytes([0xF5, 0xFB, 0xF5 + 0xFB & 0xFF, 0xF6])
    # Seven payload bytes and the checksum are wildcards: they identify one bike.
    assert message["response"].split() == ["f1", "fb", "07"] + ["??"] * 8 + ["f6"]


def test_waterrower_packets_are_short_text_lines():
    found = messages("waterrower-s4-s5")
    texts = {}
    for name, message in found.items():
        packet = bytes.fromhex(message["request"])
        assert packet.endswith(b"\r\n") and len(packet) <= 50
        texts[name] = packet[:-2].decode("ascii")
    assert texts == {
        "open_session": "USB",
        "get_model": "IV?",
        "read_distance": "IRD057",
        "close_session": "EXIT",
        "reset": "RESET",
    }
    assert bytes.fromhex(found["open_session"]["response"]) == b"_WR_\r\n"


def test_waterrower_examples():
    for example in load("waterrower-s4-s5")["protocol_details"]["examples"]:
        request, reply = example["request"], example["reply"]
        assert reply[:2] == "ID" and reply[2:6] == request[2:6]
        assert int(reply[6:], 16) == example["value"]


def test_sensel_checksums():
    reply = bytes.fromhex(messages("sensel-morph")["read_magic"]["response"])
    size = int.from_bytes(reply[2:4], "little")
    payload = reply[4 : 4 + size]
    assert payload == b"S3NS31"
    assert reply[-1] == sum(payload) & 0xFF
    details = load("sensel-morph")["protocol_details"]
    for text in [*details["start_scanning"]["writes"], details["stop_scanning"]]:
        write = bytes.fromhex(text)
        assert write[0] == 1 and len(write) == write[2] + 4
        assert write[-1] == sum(write[3:-1]) & 0xFF


def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021 if crc & 0x8000 else crc << 1) & 0xFFFF
    return crc


def test_vesc_chosen_value_requests():
    details = load("vesc-ble-uart")["protocol_details"]["selective_telemetry"]
    voltage = next(f for f in details["fields"] if f["name"] == "Input voltage")
    payloads = {
        "input_voltage_request": bytes([50]) + (1 << voltage["bit"]).to_bytes(4, "big"),
        "firmware_version_request": b"\x00",
    }
    for name, payload in payloads.items():
        frame = bytes([2, len(payload)]) + payload + crc16(payload).to_bytes(2, "big") + b"\x03"
        assert frame.hex() == details[name]


def test_radtel_session_and_scrambling():
    found = messages("radtel-rt-950-pro")
    sent = {name: bytes.fromhex(message["request"]) for name, message in found.items()}
    assert sent["start_session"] == b"PROGRAMBT9000U"
    assert bytes.fromhex(found["read_model"]["response"]) == b"RT-950".ljust(12)
    assert len(sent["choose_key"]) == 25 and sent["choose_key"][:4] == b"SEND"
    # Nothing in this spec may write: 57 and 58 are the radio's write commands.
    assert not any(frame[0] in (0x57, 0x58) for frame in sent.values())

    details = load("radtel-rt-950-pro")["protocol_details"]
    key = bytes.fromhex(details["scrambling"]["key_for_choose_key_frame"])
    assert key == b"CO 7"

    def scramble(data):
        out = bytearray(data)
        for i, value in enumerate(data):
            k = key[i % 4]
            if k != 0x20 and value not in (0x00, 0xFF, k, k ^ 0xFF):
                out[i] = value ^ k
        return bytes(out)

    example = details["scrambling"]["example"]
    plain = bytes.fromhex(example["plain"])
    assert scramble(plain).hex() == example["scrambled"]
    assert scramble(scramble(plain)) == plain
    assert int(plain[::-1].hex()) * 10 == 146_520_000

    channels = details["memory"]["regions"][0]
    assert channels["length"] == 990 * details["channel_record"]["size"]


def xor(data):
    total = 0
    for byte in data:
        total ^= byte
    return total


def test_cansmart_packets():
    found = messages("denali-cansmart")
    details = load("denali-cansmart")["protocol_details"]
    refused = {int(code, 16) for code in details["never_send"]["commands"]}
    reads, writes = set(), set()
    for name, message in found.items():
        packet = bytes.fromhex(message["request"])
        assert packet[0] == 0x53 and packet[2] not in refused, name
        (writes if message["writes"] else reads).add(packet[2])
        if name == "write_roles":
            # The role bytes come from the unit, so only the start is given.
            assert packet == bytes([0x53, 32 + 4, 0x0D])
            continue
        assert packet[1] == len(packet) and packet[-1] == xor(packet[:-1]), name
    assert reads == {0x04, 0x14, 0x15, 0x1A, 0x12, 0x1E, 0xA4, 0xA6, 0xA5, 0xA8, 0x0F, 0x0E, 0x4B}
    assert writes == {0x0D, 0xAF, 0xA0, 0xA1, 0xA2, 0xA3, 0x4C, 0x4D, 0x4E, 0x4F}
    ids = [number for product in details["products"] for number in product["ids"]]
    assert len(ids) == len(set(ids)) == 51


def test_cansmart_fuse_steps_agree_on_the_limit():
    found = messages("denali-cansmart")
    steps = [bytes.fromhex(found[f"set_fuse_limit_{n}"]["request"])[4:-1] for n in (1, 2, 3)]
    amps = steps[1][0]
    assert steps[0][0] == amps * 5
    assert int.from_bytes(steps[2], "little") == amps * 800000
    assert all(found[f"set_fuse_limit_{n}"]["advanced"] for n in (1, 2, 3))


def test_cansmart_writes_that_can_silence_the_brake_light_are_advanced():
    # A circuit can be the brake light, a turn signal or the horn. Anything that takes one
    # away from the bike, or reassigns it, needs a confirmation; handing every circuit
    # back stays one tap, because it is how a test is undone.
    found = messages("denali-cansmart")
    for name in ("write_roles", "circuit_on", "circuit_off", "all_circuits_off",
                 "enable_rule", "disable_rule"):
        assert found[name].get("advanced") is True, name
        assert "parked" in found[name]["advanced_reason"], name
    for name in ("circuit_release", "all_circuits_release"):
        assert not found[name].get("advanced"), name
    advisory = load("denali-cansmart")["device"]["safety_advisory"]
    assert advisory["severity"] == "warning"
    assert "brake light" in advisory["detail"]


def test_cansmart_rule_numbers():
    spec = load("denali-cansmart")
    details, found = spec["protocol_details"], messages("denali-cansmart")
    seen = set()
    for bike in details["rule_numbers"]["bikes"]:
        assert not seen & set(bike["ids"])
        seen |= set(bike["ids"])
        previous = None
        for line in bike["versions"]:
            first, last = line["data"]
            assert first <= last and (previous is None or first == previous + 1)
            previous = last
            for role in ("accessory", "horn", "brake_light", "lights", "lights_1", "lights_2"):
                assert line[role] and len(set(line[role])) == len(line[role])
                assert all(0 <= rule < 128 for rule in line[role])
            if "brightness" in line:
                low_1, high_1, low_2, high_2 = line["brightness"]
                assert {low_1, high_1} <= set(line["lights_1"])
                assert {low_2, high_2} <= set(line["lights_2"])
        assert previous == 113
    # The example packets name the rules of product 0 at data version 113.
    line = details["rule_numbers"]["bikes"][0]["versions"][-1]
    assert bytes.fromhex(found["set_light_brightness"]["request"])[4] == line["brightness"][0]
    assert bytes.fromhex(found["set_accessory_off_delay"]["request"])[4] == line["accessory_off_delay"]
