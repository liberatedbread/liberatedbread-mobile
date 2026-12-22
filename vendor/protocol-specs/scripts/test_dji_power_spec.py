"""Independent standard-library checks for the DJI Power YAML profiles.

The codec below is transcribed from protocol_details in the two specs. It does
not import the public DJI client or any project runtime code. All credentials,
challenges, metadata and measurements are invented fixtures from the YAML.
"""

from __future__ import annotations

import random
import re
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "device-specs" / "devices" / "dji-power-ble.yaml"
ORIGINAL_PATH = ROOT / "device-specs" / "devices" / "dji-power-1000-original-ble.yaml"
SPEC = yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))
ORIGINAL = yaml.safe_load(ORIGINAL_PATH.read_text(encoding="utf-8"))
DETAILS = SPEC["protocol_details"]
VECTORS = DETAILS["test_vectors"]
FFF0 = "0000fff0-0000-1000-8000-00805f9b34fb"


def crc8(data: bytes) -> int:
    value = 0x77
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = (value >> 1) ^ (0x8C if value & 1 else 0)
    return value


def crc16(data: bytes) -> int:
    value = 0x3692
    for byte in data:
        value ^= byte
        for _ in range(8):
            value = (value >> 1) ^ (0x8408 if value & 1 else 0)
    return value


def encode_frame(
    source: int,
    destination: int,
    sequence: int,
    flags: int,
    command: int,
    payload: bytes = b"",
    *,
    version: int = 1,
) -> bytes:
    if not 0 <= sequence <= 0xFFFF or not 0 <= version <= 0x3F:
        raise ValueError("sequence/version range")
    body = bytes((source, destination))
    body += sequence.to_bytes(2, "little")
    body += bytes((flags, 0x5A, command)) + payload
    length = len(body) + 6
    if not 13 <= length <= 0x3FF:
        raise ValueError("DUML length")
    prefix = bytes((0x55, length & 0xFF, (version << 2) | (length >> 8)))
    partial = prefix + bytes((crc8(prefix),)) + body
    return partial + crc16(partial).to_bytes(2, "little")


def decode_frame(frame: bytes) -> dict[str, object]:
    if len(frame) < 13 or frame[0] != 0x55:
        raise ValueError("short/bad start")
    length = frame[1] | ((frame[2] & 0x03) << 8)
    if length != len(frame) or not 13 <= length <= 0x3FF:
        raise ValueError("length mismatch")
    version = frame[2] >> 2
    if version != 1:
        raise ValueError("not DUML v1")
    if frame[3] != crc8(frame[:3]):
        raise ValueError("CRC8")
    if frame[-2:] != crc16(frame[:-2]).to_bytes(2, "little"):
        raise ValueError("CRC16")
    return {
        "source": frame[4],
        "destination": frame[5],
        "sequence": int.from_bytes(frame[6:8], "little"),
        "flags": frame[8],
        "command_set": frame[9],
        "command": frame[10],
        "payload": frame[11:-2],
        "version": version,
    }


class DumlStream:
    def __init__(self) -> None:
        self.buffer = bytearray()

    def feed(self, data: bytes) -> list[dict[str, object]]:
        self.buffer.extend(data)
        packets = []
        while self.buffer:
            start = self.buffer.find(0x55)
            if start < 0:
                self.buffer.clear()
                break
            if start:
                del self.buffer[:start]
            if len(self.buffer) < 4:
                break
            if self.buffer[2] >> 2 != 1 or self.buffer[3] != crc8(self.buffer[:3]):
                del self.buffer[0]
                continue
            length = self.buffer[1] | ((self.buffer[2] & 0x03) << 8)
            if not 13 <= length <= 0x3FF:
                del self.buffer[0]
                continue
            if len(self.buffer) < length:
                break
            candidate = bytes(self.buffer[:length])
            try:
                packet = decode_frame(candidate)
            except ValueError:
                del self.buffer[0]
            else:
                del self.buffer[:length]
                packets.append(packet)
        return packets


def normalize_pair_key(value: str) -> bytes:
    key = value.strip()
    if re.fullmatch(r"[0-9A-Fa-f]{32}", key) is None:
        raise ValueError("pair key must be exactly 32 ASCII hexadecimal characters")
    return key.encode("ascii").lower()


class PlaintextAuthenticator:
    def __init__(self, pair_key: str) -> None:
        self.key = normalize_pair_key(pair_key)
        self.attempts = 0
        self.stage = "new"
        self.requests: list[bytes] = []
        self.challenges: list[bytes] = []

    def start_handshake(self) -> bytes:
        if self.attempts == 2:
            raise ValueError("authentication attempts exhausted")
        self.attempts += 1
        self.stage = "challenge"
        request = b"\x00"
        self.requests.append(request)
        return request

    def receive(self, payload: bytes) -> bytes | None:
        if self.stage == "challenge":
            if payload[:1] != b"\x00" or len(payload) < 5:
                raise ValueError("invalid challenge")
            challenge = payload[1:5]
            self.challenges.append(challenge)
            self.stage = "check"
            request = b"\x01" + challenge + self.key + b"\x00"
            self.requests.append(request)
            return request
        if self.stage != "check":
            raise ValueError("unexpected auth response")
        if payload[:1] == b"\x00":
            self.stage = "authenticated"
            return None
        if payload[:1] == b"\x03" and len(payload) >= 5 and self.attempts < 2:
            return self.start_handshake()
        status = payload[:1].hex() or "missing"
        raise ValueError(f"authentication rejected: {status}")


class ResponseRouter:
    def __init__(self) -> None:
        self.pending: dict[int, int] = {}

    def expect(self, sequence: int, command: int) -> None:
        self.pending[sequence] = command

    def accept(self, packet: dict[str, object]) -> bool:
        sequence = packet["sequence"]
        command = self.pending.get(sequence)
        if (
            command is None
            or packet["command_set"] != 0x5A
            or packet["command"] != command
            or not packet["flags"] & 0x80
        ):
            return False
        del self.pending[sequence]
        return True


def keyed_header(timestamp_ms: int) -> bytes:
    if not 0 <= timestamp_ms <= 0xFFFFFFFFFFFFFFFF:
        raise ValueError("timestamp")
    return b"\x00\x00\x10\x00" + timestamp_ms.to_bytes(8, "little") + bytes(4)


def build_keyed(entries: list[tuple[int, bytes]], timestamp_ms: int = 1000) -> bytes:
    output = bytearray(keyed_header(timestamp_ms))
    for key, value in entries:
        if not 0 <= key <= 0xFF or len(value) > 0xFFFF:
            raise ValueError("keyed entry range")
        output += bytes((key, 0x10)) + len(value).to_bytes(2, "little") + value
    return bytes(output)


def parse_keyed_body(body: bytes) -> dict[int, bytes]:
    records: dict[int, bytes] = {}
    offset = 0
    while offset + 4 <= len(body):
        key = body[offset]
        marker = body[offset + 1]
        length = int.from_bytes(body[offset + 2 : offset + 4], "little")
        end = offset + 4 + length
        if marker != 0x10 or end > len(body):
            raise ValueError("malformed keyed record")
        if key in records:
            raise ValueError("ambiguous duplicate key")
        records[key] = body[offset + 4 : end]
        offset = end
    if offset != len(body):
        raise ValueError("trailing keyed bytes")
    return records


def parse_keyed_payload(payload: bytes) -> dict[int, bytes]:
    if len(payload) >= 16 and payload[2:4] == b"\x10\x00":
        return parse_keyed_body(payload[16:])
    if len(payload) >= 20 and payload[6:8] == b"\x10\x00":
        return parse_keyed_body(payload[20:])
    raise ValueError("missing keyed header")


def parse_get_response(payload: bytes) -> tuple[int, dict[int, bytes]]:
    if len(payload) < 20 or payload[6:8] != b"\x10\x00":
        raise ValueError("GET response envelope")
    status = int.from_bytes(payload[:4], "little")
    if status not in (0, 1, 2, 3):
        raise ValueError("unknown GET status")
    return status, parse_keyed_body(payload[20:])


def parse_set_ack(payload: bytes, expected_keys: set[int]) -> None:
    records = parse_keyed_payload(payload)
    for key in expected_keys:
        value = records.get(key)
        if value is None or len(value) != 4:
            raise ValueError("missing/malformed key ACK")
        if int.from_bytes(value, "little") != 0:
            raise ValueError("rejected key ACK")


def parse_charge_limits(value: bytes) -> dict[str, int]:
    if len(value) != 24:
        raise ValueError("charge limits need six u32 values")
    numbers = [int.from_bytes(value[index : index + 4], "little") for index in range(0, 24, 4)]
    result: dict[str, int] = {}
    for name, (maximum, minimum, current) in zip(
        ("recharge", "discharge"), (numbers[:3], numbers[3:]), strict=True
    ):
        if not 0 <= minimum < maximum <= 100 or not minimum <= current <= maximum:
            raise ValueError("invalid charge bounds")
        result.update(
            {
                f"{name}_maximum": maximum,
                f"{name}_minimum": minimum,
                f"{name}_current": current,
            }
        )
    if result["discharge_current"] >= result["recharge_current"]:
        raise ValueError("crossed limits")
    return result


def build_charge_limit_set(
    current: bytes,
    discharge: int,
    recharge: int,
    reserve_value: bytes,
    *,
    timestamp_ms: int = 1000,
) -> bytes:
    parse_charge_limits(current)
    if not 5 <= discharge < recharge <= 95:
        raise ValueError("requested range")
    updated = bytearray(current)
    updated[8:12] = recharge.to_bytes(4, "little")
    updated[20:24] = discharge.to_bytes(4, "little")
    if len(reserve_value) < 4:
        raise ValueError("reserve record")
    reserve = bytearray(reserve_value)
    level = min(max(int.from_bytes(reserve[2:4], "little"), discharge + 5), recharge)
    reserve[2:4] = level.to_bytes(2, "little")
    rules = bytes.fromhex(DETAILS["keyed_config"]["records"][0x0E]["client_rules_1_6_9_hex"])
    return build_keyed(
        [(0x05, bytes(updated)), (0x06, bytes(reserve)), (0x0E, rules)], timestamp_ms
    )


def build_tlv(tag: int, value: bytes) -> bytes:
    if not 0 <= tag <= 0xFFFF or len(value) > 0xFFFF:
        raise ValueError("TLV range")
    return tag.to_bytes(2, "little") + len(value).to_bytes(2, "little") + value


def client_declaration_text(value: bytes) -> str:
    if len(value) != 14:
        raise ValueError("client declaration total length")
    declared = int.from_bytes(value[:2], "little")
    if declared != 12 or len(value) - 2 != declared:
        raise ValueError("client declaration prefix length")
    try:
        text = value[2:].decode("ascii")
    except UnicodeDecodeError as error:
        raise ValueError("client declaration is not ASCII") from error
    if len(text) % 2 or re.fullmatch(r"[0-9A-Fa-f]+", text) is None:
        raise ValueError("client declaration is not ASCII hexadecimal")
    bytes.fromhex(text)
    return text


def build_display_timeout_set(current: bytes, field: str, seconds: int) -> bytes:
    record_info = DETAILS["keyed_config"]["records"][0x0C]
    if len(current) != 13:
        raise ValueError("display record length")
    if field not in record_info["domains"] or seconds not in record_info["domains"][field]:
        raise ValueError("unsupported timeout option")
    offsets = {
        "device_timeout_seconds": 0,
        "screen_timeout_seconds": 4,
        "ac_timeout_seconds": 8,
    }
    updated = bytearray(current)
    offset = offsets[field]
    updated[offset : offset + 4] = seconds.to_bytes(4, "little")
    rules = bytes.fromhex(
        DETAILS["keyed_config"]["records"][0x0E]["client_rules_1_7_1_hex"]
    )
    return build_keyed([(0x0C, bytes(updated)), (0x0E, rules)], 1000)


def parse_charger_value(value: bytes) -> list[dict[str, object]]:
    rows = []
    identities = set()
    for tag, row in parse_tlvs(value):
        if len(row) < 65:
            raise ValueError("charger row prefix")
        identity = row[0], row[1]
        if identity in identities:
            raise ValueError("duplicate charger identity")
        identities.add(identity)
        rows.append({"tag": tag, "row": row, "tail": row[65:]})
    return rows


def build_charger_set(current: bytes, station_to_car_watts: int) -> bytes:
    rows = parse_charger_value(current)
    if len(rows) != 1:
        raise ValueError("ambiguous charger list")
    row = bytearray(rows[0]["row"])
    if (row[0], row[1], row[2]) != (5, 2, 4) or row[3] != 1 or row[4] != 3:
        raise ValueError("charger identity/mode")
    maximum = int.from_bytes(row[17:21], "little")
    minimum = int.from_bytes(row[21:25], "little")
    if not minimum <= station_to_car_watts <= maximum:
        raise ValueError("charger power bounds")
    row[25:29] = station_to_car_watts.to_bytes(4, "little")
    value = build_tlv(0x000A, bytes(row))
    rules = bytes.fromhex(DETAILS["keyed_config"]["records"][0x0E]["client_rules_1_6_9_hex"])
    return build_keyed([(0x0A, value), (0x0E, rules)], 1000)


def validate_period_row(row: bytes) -> None:
    if len(row) != 10:
        raise ValueError("tariff row length")
    if row[0] not in (1, 2) or row[1] not in (1, 2):
        raise ValueError("tariff type/recurrence")
    mask = int.from_bytes(row[2:6], "little")
    if row[1] == 2 and not 1 <= mask <= 0x7F:
        raise ValueError("weekday mask")
    start = row[6:8]
    end = row[8:10]
    if start[0] > 23 or end[0] > 23 or start[1] > 59 or end[1] > 59:
        raise ValueError("tariff time range")
    if start == end:
        raise ValueError("zero-length tariff period")


def parse_tariff_value(data: bytes) -> list[dict[str, object]]:
    periods = []
    for _tag, row in parse_tlvs(data):
        validate_period_row(row)
        periods.append(
            {
                "type": "peak" if row[0] == 1 else "off_peak",
                "recurrence": row[1],
                "weekday_mask": int.from_bytes(row[2:6], "little"),
                "start": f"{row[6]:02d}:{row[7]:02d}",
                "end": f"{row[8]:02d}:{row[9]:02d}",
            }
        )
    return periods


def build_tariff_value(rows: list[bytes]) -> bytes:
    for row in rows:
        validate_period_row(row)
    return b"".join(build_tlv(0x0016, row) for row in rows)


def parse_tlvs(data: bytes) -> list[tuple[int, bytes]]:
    records = []
    offset = 0
    while offset + 4 <= len(data):
        tag = int.from_bytes(data[offset : offset + 2], "little")
        length = int.from_bytes(data[offset + 2 : offset + 4], "little")
        end = offset + 4 + length
        if end > len(data):
            raise ValueError("TLV exceeds container")
        records.append((tag, data[offset + 4 : end]))
        offset = end
    if offset != len(data):
        raise ValueError("partial TLV")
    return records


def values_for(records: list[tuple[int, bytes]], tag: int) -> list[bytes]:
    return [value for candidate, value in records if candidate == tag]


def parse_accessory(port: bytes) -> tuple[int, list[dict[str, object]]] | None:
    for container in values_for(parse_tlvs(port[8:]), 0x3038):
        if len(container) < 17:
            continue
        inputs = []
        for rows in values_for(parse_tlvs(container[17:]), 0x3039):
            for row in values_for(parse_tlvs(rows), 0x303A):
                if len(row) < 13:
                    continue
                inputs.append(
                    {
                        "form": row[0],
                        "output_w": int.from_bytes(row[1:3], "little"),
                        "input_w": int.from_bytes(row[3:5], "little"),
                        "output_v": int.from_bytes(row[5:9], "little") / 100,
                        "input_v": int.from_bytes(row[9:13], "little") / 100,
                    }
                )
        return container[16], inputs
    return None


def parse_report(payload: bytes) -> dict[str, object]:
    if len(payload) < 20 or payload[2:4] != b"\x10\x00":
        raise ValueError("report header")
    top = parse_tlvs(payload[16:])
    result: dict[str, object] = {}
    battery_values = values_for(top, 0x3020)
    if battery_values:
        battery = battery_values[0]
        if len(battery) >= 9:
            result.update(
                battery_percent=int.from_bytes(battery[0:2], "little") / 100,
                duration_minutes=int.from_bytes(battery[2:4], "little"),
                time_type=battery[4],
                primary_battery_percent=int.from_bytes(battery[5:7], "little") / 100,
                primary_runtime_minutes=int.from_bytes(battery[7:9], "little"),
            )
        result["temperature_c"] = None
        if len(battery) >= 12 and battery[11] in (1, 2, 3):
            result["temperature_c"] = int.from_bytes(
                battery[9:11], "little", signed=True
            ) / 100
        status = battery[12] if len(battery) >= 13 else None
        result["primary_status"] = {1: "recharging", 2: "discharging"}.get(status)
    power_values = values_for(top, 0x3030)
    if not power_values or len(power_values[0]) < 4:
        return result
    power = power_values[0]
    result["total_output_w"] = int.from_bytes(power[0:2], "little")
    result["total_input_w"] = int.from_bytes(power[2:4], "little")
    group_output: dict[int, int] = {}
    group_input: dict[int, int] = {}
    interface_output: dict[int, int] = {}
    interface_input: dict[int, int] = {}
    interfaces = []
    for container in values_for(parse_tlvs(power[4:]), 0x3031):
        for group in values_for(parse_tlvs(container), 0x3032):
            if not group:
                continue
            group_type = group[0]
            for wrapper in values_for(parse_tlvs(group[1:]), 0x3033):
                for port in values_for(parse_tlvs(wrapper), 0x3034):
                    if len(port) < 8:
                        continue
                    kind = port[1]
                    output_w = int.from_bytes(port[3:5], "little")
                    input_w = int.from_bytes(port[5:7], "little")
                    item: dict[str, object] = {
                        "group": group_type,
                        "sequence": port[0],
                        "type": kind,
                        "switch": port[2],
                        "output_w": output_w,
                        "input_w": input_w,
                    }
                    accessory = parse_accessory(port)
                    if accessory is not None:
                        item["accessory_type"], item["accessory_inputs"] = accessory
                    interfaces.append(item)
                    group_output[group_type] = group_output.get(group_type, 0) + output_w
                    group_input[group_type] = group_input.get(group_type, 0) + input_w
                    interface_output[kind] = interface_output.get(kind, 0) + output_w
                    interface_input[kind] = interface_input.get(kind, 0) + input_w
    result["interfaces"] = interfaces
    result["grid_output_w"] = group_output.get(1, 0)
    result["charge_input_w"] = group_input.get(1, 0)
    result["ac_output_w"] = group_output.get(2, 0)
    result["dc_output_w"] = group_output.get(3, 0)
    result["sdc_input_w"] = interface_input.get(5, 0) + interface_input.get(6, 0)
    return result


def charging_state(time_type: int | None, input_w: int | None) -> bool | None:
    if time_type in (0, 2):
        return False
    if time_type == 1 and input_w is not None:
        return input_w > 0
    return None


def build_get(keys: list[int]) -> bytes:
    return b"\x00" + b"".join(
        (key | 0x1000).to_bytes(2, "little") for key in keys
    )


def settings_ack(report: dict[str, object]) -> bytes | None:
    if (
        report["command_set"] != 0x5A
        or report["command"] != 0x62
        or report["destination"] != 0x02
        or report["flags"] & 0x80
        or not report["flags"] & 0x60
    ):
        return None
    return encode_frame(
        report["destination"],
        report["source"],
        report["sequence"],
        0x80,
        report["command"],
        b"\x01",
        version=report["version"],
    )


def car_charger_fields(mode: int, rules: list[int] | None) -> tuple[str, ...]:
    if mode == 2:
        return "car_to_station_power", "car_to_station_voltage"
    if mode == 3:
        return "station_to_car_power", "station_to_car_voltage"
    if mode != 1:
        return ()
    powers = ("car_to_station_power", "station_to_car_power")
    if rules is None:
        return powers
    if 0 in rules:
        return powers + ("auto_voltage",)
    return powers + ("car_to_station_voltage", "station_to_car_voltage")


def confirm_readback(
    readings: list[dict[str, object]], expected: dict[str, object]
) -> tuple[int | None, list[int]]:
    delays = []
    for attempt, reading in enumerate(readings[:9]):
        if attempt:
            delays.append(2)
        if all(reading.get(key) == value for key, value in expected.items()):
            return attempt + 1, delays
    return None, delays


def vector_frame(name: str) -> bytes:
    return bytes.fromhex(VECTORS[name])


def advertisement_matches(spec: dict, company_id: int, payload: bytes) -> bool:
    for method in spec["device"]["discovery"].get("methods", []):
        matcher = method.get("ble", {}).get("manufacturer_data", {})
        if company_id != matcher.get("company_id"):
            continue
        pattern = bytes.fromhex(matcher["pattern"])
        mask = bytes.fromhex(matcher["mask"])
        if len(pattern) != len(mask) or len(payload) < len(pattern):
            continue
        if matcher["match"] == "masked" and all(
            (actual & bits) == (expected & bits)
            for actual, expected, bits in zip(
                payload[: len(pattern)], pattern, mask, strict=True
            )
        ):
            return True
    return False


def select_gatt_layout(services: dict[str, set[str]]) -> tuple[str, str, str] | None:
    for layout in DETAILS["gatt_selection"]["preference"]:
        characteristics = services.get(layout["service"], set())
        if layout["notify"] in characteristics and layout["write"] in characteristics:
            return layout["service"], layout["notify"], layout["write"]
    return None


def test_crc_known_answers_and_exact_auth_start_frame() -> None:
    answers = VECTORS["crc_known_answers"]
    assert crc8(b"") == answers["crc8_empty"] == 0x77
    assert crc16(b"") == answers["crc16_empty"] == 0x3692
    assert crc8(b"123456789") == answers["crc8_ascii_123456789"] == 0xFB
    assert crc16(b"123456789") == answers["crc16_ascii_123456789"] == 0x7109
    header = bytes.fromhex(answers["auth_header_hex"])
    assert crc8(header) == answers["auth_header_crc8"] == 0x66
    false_large_header = bytes.fromhex(answers["false_large_header_hex"])
    assert crc8(false_large_header[:3]) == answers["false_large_header_expected_crc8"] == 0xD9
    assert false_large_header[3] != 0xD9
    start = vector_frame("auth_start_frame_hex")
    assert crc16(start[:-2]) == answers["auth_start_crc16"] == 0x9E73
    expected = encode_frame(0x02, 0xAB, 0x1001, 0x20, 0x6A, b"\x00")
    assert expected == start
    assert start.hex() == "550e046602ab0110205a6a00739e"
    assert decode_frame(start) == {
        "source": 2,
        "destination": 0xAB,
        "sequence": 0x1001,
        "flags": 0x20,
        "command_set": 0x5A,
        "command": 0x6A,
        "payload": b"\x00",
        "version": 1,
    }


@pytest.mark.parametrize(
    ("name", "source", "destination", "sequence", "flags", "command"),
    [
        ("auth_check_frame_hex", 2, 0xAB, 0x1002, 0x20, 0x6A),
        ("auth_challenge_1_frame_hex", 0xAB, 2, 0x1001, 0x80, 0x6A),
        ("auth_reject_03_frame_hex", 0xAB, 2, 0x1002, 0x80, 0x6A),
        ("auth_challenge_2_frame_hex", 0xAB, 2, 0x1003, 0x80, 0x6A),
        ("auth_retry_check_frame_hex", 2, 0xAB, 0x1004, 0x20, 0x6A),
        ("auth_success_frame_hex", 0xAB, 2, 0x1004, 0x80, 0x6A),
        ("get_charge_limit_frame_hex", 2, 0xAB, 0x1005, 0x20, 0x60),
        ("config_get_response_frame_hex", 0xAB, 2, 0x1005, 0x80, 0x60),
        ("set_ack_frame_hex", 0xAB, 2, 0x1006, 0x80, 0x63),
        ("battery_report_frame_hex", 0xAB, 2, 0x2000, 0x00, 0x61),
    ],
)
def test_exact_frame_vectors_round_trip(
    name: str, source: int, destination: int, sequence: int, flags: int, command: int
) -> None:
    raw = vector_frame(name)
    packet = decode_frame(raw)
    assert (packet["source"], packet["destination"]) == (source, destination)
    assert (packet["sequence"], packet["flags"], packet["command"]) == (
        sequence,
        flags,
        command,
    )
    assert encode_frame(source, destination, sequence, flags, command, packet["payload"]) == raw


def test_auth_payloads_use_ascii_key_and_fresh_challenges() -> None:
    key = VECTORS["pair_key_ascii"]
    first = decode_frame(vector_frame("auth_check_frame_hex"))["payload"]
    retry = decode_frame(vector_frame("auth_retry_check_frame_hex"))["payload"]
    assert first == b"\x01\x11\x22\x33\x44" + key.encode("ascii") + b"\x00"
    assert retry == b"\x01\x55\x66\x77\x88" + key.encode("ascii") + b"\x00"
    assert len(first) == len(retry) == 38
    assert first[5:37] == retry[5:37] == key.encode("ascii")
    assert first[5:37] != bytes.fromhex(key)


def test_pair_key_normalization_and_rejection() -> None:
    assert normalize_pair_key("  AB" + "CD" * 15 + "\n") == b"ab" + b"cd" * 15
    for invalid in ("", "ab", "z" * 32, "0" * 31, "0" * 33, "é" * 32):
        with pytest.raises(ValueError):
            normalize_pair_key(invalid)
    same_length_non_hex = (
        "+" + "0" * 31,
        "-" + "0" * 31,
        "0x" + "0" * 30,
        "0X" + "a" * 30,
        "0" * 15 + "_" + "0" * 16,
        "0" * 31 + "_",
    )
    for invalid in same_length_non_hex:
        assert len(invalid) == 32
        with pytest.raises(ValueError, match="32 ASCII hexadecimal"):
            normalize_pair_key(invalid)


def test_authentication_success_direct() -> None:
    auth = PlaintextAuthenticator(VECTORS["pair_key_ascii"])
    assert auth.start_handshake() == b"\x00"
    challenge = decode_frame(vector_frame("auth_challenge_1_frame_hex"))["payload"]
    check = auth.receive(challenge)
    assert check == decode_frame(vector_frame("auth_check_frame_hex"))["payload"]
    success = decode_frame(vector_frame("auth_success_frame_hex"))["payload"]
    assert auth.receive(success) is None
    assert auth.stage == "authenticated"
    assert auth.attempts == 1


def test_authentication_status_03_retries_full_handshake_once() -> None:
    auth = PlaintextAuthenticator(VECTORS["pair_key_ascii"])
    auth.start_handshake()
    first_challenge = decode_frame(vector_frame("auth_challenge_1_frame_hex"))["payload"]
    first_check = auth.receive(first_challenge)
    rejected = decode_frame(vector_frame("auth_reject_03_frame_hex"))["payload"]
    assert auth.receive(rejected) == b"\x00"
    second_challenge = decode_frame(vector_frame("auth_challenge_2_frame_hex"))["payload"]
    second_check = auth.receive(second_challenge)
    assert second_check != first_check
    assert second_check[1:5] == b"\x55\x66\x77\x88"
    assert auth.challenges == [b"\x11\x22\x33\x44", b"\x55\x66\x77\x88"]
    assert auth.requests == [
        b"\x00",
        first_check,
        b"\x00",
        second_check,
    ]
    assert auth.receive(b"\x00") is None
    assert auth.attempts == 2


def test_authentication_persistent_03_stops_after_one_retry() -> None:
    auth = PlaintextAuthenticator(VECTORS["pair_key_ascii"])
    auth.start_handshake()
    auth.receive(b"\x00\x11\x22\x33\x44")
    assert auth.receive(b"\x03" + bytes(4)) == b"\x00"
    auth.receive(b"\x00\x55\x66\x77\x88")
    with pytest.raises(ValueError, match="rejected: 03"):
        auth.receive(b"\x03" + bytes(4))
    assert len(auth.requests) == 4
    assert auth.stage != "authenticated"


@pytest.mark.parametrize("status", [b"", b"\x01", b"\x02", b"\xff", b"\x03", b"\x03\x00\x00\x00"])
def test_authentication_other_or_short_status_does_not_retry(status: bytes) -> None:
    auth = PlaintextAuthenticator(VECTORS["pair_key_ascii"])
    auth.start_handshake()
    auth.receive(b"\x00\x11\x22\x33\x44")
    with pytest.raises(ValueError, match="rejected"):
        auth.receive(status)
    assert len(auth.requests) == 2


@pytest.mark.parametrize("challenge", [b"", b"\x00" * 4, b"\x01" + bytes(4), b"\x03" + bytes(4)])
def test_invalid_challenge_never_sends_key(challenge: bytes) -> None:
    auth = PlaintextAuthenticator(VECTORS["pair_key_ascii"])
    auth.start_handshake()
    with pytest.raises(ValueError, match="invalid challenge"):
        auth.receive(challenge)
    assert auth.requests == [b"\x00"]


def test_invalid_retry_challenge_does_not_send_key_again() -> None:
    auth = PlaintextAuthenticator(VECTORS["pair_key_ascii"])
    auth.start_handshake()
    auth.receive(b"\x00\x11\x22\x33\x44")
    auth.receive(b"\x03" + bytes(4))
    with pytest.raises(ValueError, match="invalid challenge"):
        auth.receive(b"\x00" * 4)
    assert len(auth.requests) == 3
    assert auth.requests[-1] == b"\x00"


def test_response_router_rejects_stale_wrong_command_and_nonresponse() -> None:
    router = ResponseRouter()
    router.expect(0x1004, 0x6A)
    success = decode_frame(vector_frame("auth_success_frame_hex"))
    assert router.accept(success) is True
    router.expect(0x1004, 0x6A)
    for changed in (
        {"sequence": 0x1003},
        {"command": 0x60},
        {"command_set": 0x5B},
        {"flags": 0x00},
    ):
        packet = dict(success) | changed
        assert router.accept(packet) is False
        assert router.pending == {0x1004: 0x6A}
    assert router.accept(success) is True
    assert not router.pending


def test_frame_rejects_bad_start_length_version_and_crc() -> None:
    raw = vector_frame("battery_report_frame_hex")
    mutations = []
    for index, value in ((0, 0x54), (1, raw[1] ^ 1), (2, raw[2] + 4), (3, raw[3] ^ 1), (-1, raw[-1] ^ 1)):
        changed = bytearray(raw)
        changed[index] = value
        mutations.append(bytes(changed))
    mutations.extend((b"", raw[:-1], raw + b"\x00"))
    for malformed in mutations:
        with pytest.raises(ValueError):
            decode_frame(malformed)


def test_stream_every_two_part_split_of_large_report() -> None:
    raw = vector_frame("battery_report_frame_hex")
    for split in range(len(raw) + 1):
        stream = DumlStream()
        packets = stream.feed(raw[:split])
        packets.extend(stream.feed(raw[split:]))
        assert len(packets) == 1, split
        assert packets[0]["payload"] == bytes.fromhex(VECTORS["battery_report_payload_hex"])
        assert not stream.buffer, split


def test_stream_arbitrary_chunking_coalescing_and_noise() -> None:
    first = vector_frame("auth_start_frame_hex")
    second = vector_frame("config_get_response_frame_hex")
    third = vector_frame("battery_report_frame_hex")
    wire = b"noise" + first + b"more-noise" + second + third
    for seed in range(40):
        randomizer = random.Random(seed)
        stream = DumlStream()
        packets = []
        offset = 0
        while offset < len(wire):
            size = randomizer.randint(1, 23)
            packets.extend(stream.feed(wire[offset : offset + size]))
            offset += size
        assert [packet["command"] for packet in packets] == [0x6A, 0x60, 0x61], seed
        assert not stream.buffer, seed


def test_stream_bad_crc_and_false_start_resynchronize_without_losing_inner_frame() -> None:
    valid = vector_frame("auth_start_frame_hex")
    corrupt = bytearray(vector_frame("config_get_response_frame_hex"))
    corrupt[-1] ^= 0x80
    outer_payload = b"\x00" + valid
    outer = bytearray(encode_frame(0xAB, 2, 7, 0, 0x66, outer_payload))
    outer[-1] ^= 1
    stream = DumlStream()
    packets = stream.feed(bytes(corrupt) + outer + valid)
    assert [packet["sequence"] for packet in packets] == [0x1001, 0x1001]
    assert not stream.buffer


def test_stream_bad_length_recovers_and_retains_partial_header() -> None:
    valid = vector_frame("auth_start_frame_hex")
    stream = DumlStream()
    assert stream.feed(b"\x00\x01\x55\x00\x00" + valid[:1]) == []
    packets = stream.feed(valid[1:])
    assert [packet["command"] for packet in packets] == [0x6A]
    assert not stream.buffer
    assert stream.feed(b"no start bytes") == []
    assert not stream.buffer


def test_config_get_decodes_sanitized_records_exactly() -> None:
    packet = decode_frame(vector_frame("config_get_response_frame_hex"))
    status, records = parse_get_response(packet["payload"])
    assert status == 0
    assert parse_charge_limits(records[0x05]) == {
        "recharge_maximum": 95,
        "recharge_minimum": 40,
        "recharge_current": 85,
        "discharge_maximum": 60,
        "discharge_minimum": 5,
        "discharge_current": 25,
    }
    display = records[0x0C]
    assert len(display) == 13
    assert [int.from_bytes(display[index : index + 4], "little") for index in (0, 4, 8)] == [0, 1800, 43200]
    assert display[12] == 1
    assert int.from_bytes(records[0x15], "little", signed=True) == -420
    assert records[0x02] == b"\x01"
    assert set(records) == {0x02, 0x05, 0x0C, 0x15}


def test_get_status_complete_vs_individual_fallback_gate() -> None:
    payload = decode_frame(vector_frame("config_get_response_frame_hex"))["payload"]
    for status, complete in ((0, True), (2, True), (1, False), (3, False)):
        changed = status.to_bytes(4, "little") + payload[4:]
        decoded_status, records = parse_get_response(changed)
        assert (decoded_status in (0, 2)) is complete
        assert 0x05 in records


def test_keyed_header_uses_full_u64_and_timestamp_marker_is_not_confused() -> None:
    timestamp = 0x0000019E00100000
    payload = build_keyed([(0x15, (60).to_bytes(2, "little"))], timestamp)
    assert payload[:16] == keyed_header(timestamp)
    assert parse_keyed_payload(payload)[0x15] == b"\x3c\x00"
    get_payload = bytes(4) + payload
    assert parse_keyed_payload(get_payload)[0x15] == b"\x3c\x00"
    assert keyed_header(1000).hex() == "00001000e80300000000000000000000"


def test_keyed_records_reject_bad_marker_truncation_trailing_and_duplicate() -> None:
    valid = build_keyed([(0x15, b"\x3c\x00")])
    malformed = [
        valid[:19] + b"\x11" + valid[20:],
        valid[:-1],
        valid + b"\x00",
        valid[:18] + b"\xff\x00" + valid[20:],
        build_keyed([(0x15, b"\x3c\x00"), (0x15, b"\x3d\x00")]),
    ]
    for payload in malformed:
        with pytest.raises(ValueError):
            parse_keyed_payload(payload)


def test_set_ack_requires_every_key_and_zero_u32() -> None:
    payload = decode_frame(vector_frame("set_ack_frame_hex"))["payload"]
    parse_set_ack(payload, {0x05, 0x0E})
    with pytest.raises(ValueError, match="missing"):
        parse_set_ack(payload, {0x18})
    records = bytearray(payload)
    records[-4:] = b"\x01\x00\x00\x00"
    with pytest.raises(ValueError, match="rejected"):
        parse_set_ack(bytes(records), {0x05, 0x0E})
    records[-4:] = b"\x00"
    with pytest.raises(ValueError):
        parse_set_ack(bytes(records), {0x05, 0x0E})


def test_charge_limit_set_exact_vector_preserves_bounds_flags_tail_and_rules() -> None:
    packet = decode_frame(vector_frame("config_get_response_frame_hex"))
    _, records = parse_get_response(packet["payload"])
    payload = build_charge_limit_set(
        records[0x05], 30, 80, bytes.fromhex("01010500ffee")
    )
    assert payload == bytes.fromhex(VECTORS["charge_limit_set_payload_hex"])
    updated = parse_keyed_payload(payload)
    assert updated[0x05] == records[0x05][:8] + (80).to_bytes(4, "little") + records[0x05][12:20] + (30).to_bytes(4, "little")
    assert updated[0x06].hex() == "01012300ffee"
    assert updated[0x0E] == b"\x0c\x00" + b"1e00efffff3f"
    parse_set_ack(decode_frame(vector_frame("set_ack_frame_hex"))["payload"], set(updated))


def test_charge_limit_validation_rejects_invalid_or_crossed_records() -> None:
    valid_values = (95, 40, 85, 60, 5, 25)
    for values in (
        (95, 40, 85, 60, 5, 85),
        (95, 40, 85, 60, 5, 61),
        (40, 40, 40, 60, 5, 25),
        (101, 40, 85, 60, 5, 25),
        (95, 40, 85, 60, 5, 95),
        (95, 50, 45, 60, 5, 25),
    ):
        raw = b"".join(value.to_bytes(4, "little") for value in values)
        with pytest.raises(ValueError):
            parse_charge_limits(raw)
    raw = b"".join(value.to_bytes(4, "little") for value in valid_values)
    for malformed in (raw[:23], raw + b"\x00"):
        with pytest.raises(ValueError):
            parse_charge_limits(malformed)


def test_battery_report_decodes_without_accessory_serial() -> None:
    packet = decode_frame(vector_frame("battery_report_frame_hex"))
    assert packet["payload"].hex() == VECTORS["battery_report_payload_hex"]
    parsed = parse_report(packet["payload"])
    expected = VECTORS["decoded_battery_report"]
    for key in (
        "battery_percent",
        "duration_minutes",
        "time_type",
        "primary_battery_percent",
        "primary_runtime_minutes",
        "temperature_c",
        "primary_status",
        "total_output_w",
        "total_input_w",
        "grid_output_w",
        "ac_output_w",
        "dc_output_w",
        "sdc_input_w",
    ):
        assert parsed[key] == expected[key], key
    grid, ac, usb, sdc = parsed["interfaces"]
    assert (grid["group"], grid["output_w"]) == (1, 136)
    assert (ac["group"], ac["output_w"]) == (2, 19)
    assert (usb["type"], usb["output_w"]) == (4, 8)
    assert sdc["accessory_type"] == expected["accessory_type"] == 4
    assert sdc["accessory_inputs"] == [
        {
            "form": 1,
            "output_w": 0,
            "input_w": 43,
            "output_v": 0.0,
            "input_v": 40.12,
        }
    ]
    assert b"INVENTED-ACCESS0" in packet["payload"]
    assert "INVENTED-ACCESS0" not in repr(parsed)


def test_charging_requires_time_type_and_known_input() -> None:
    cases = (
        (0, 0, False),
        (0, 100, False),
        (2, 0, False),
        (2, 100, False),
        (1, None, None),
        (1, 0, False),
        (1, 1, True),
        (None, 100, None),
        (255, 100, None),
    )
    for time_type, input_w, expected in cases:
        assert charging_state(time_type, input_w) is expected


def test_keyed_get_encoding_and_initial_key_order() -> None:
    assert build_get([0x05]) == b"\x00\x05\x10"
    initial = [0x00, 0x02, 0x05, 0x06, 0x0C, 0x0D, 0x0E, 0x15]
    assert build_get(initial).hex() == "0000100210051006100c100d100e101510"
    request = decode_frame(vector_frame("get_charge_limit_frame_hex"))
    assert request["payload"] == build_get([0x05])


def test_settings_report_ack_preserves_sequence_addresses_and_command() -> None:
    payload = build_keyed([(0x15, (60).to_bytes(2, "little"))], 1)
    report = decode_frame(encode_frame(0xAB, 2, 0x2345, 0x40, 0x62, payload))
    raw_ack = settings_ack(report)
    assert raw_ack is not None
    ack = decode_frame(raw_ack)
    assert ack == {
        "source": 2,
        "destination": 0xAB,
        "sequence": 0x2345,
        "flags": 0x80,
        "command_set": 0x5A,
        "command": 0x62,
        "payload": b"\x01",
        "version": 1,
    }
    assert report["sequence"] == 0x2345


def test_settings_report_ack_only_when_requested_addressed_and_not_response() -> None:
    payload = build_keyed([(0x15, b"\x3c\x00")], 1)
    cases = (
        (0x00, 2, 0x62),
        (0x06, 2, 0x62),
        (0x80, 2, 0x62),
        (0xA0, 2, 0x62),
        (0xC0, 2, 0x62),
        (0xE0, 2, 0x62),
        (0x40, 3, 0x62),
        (0x40, 2, 0x61),
        (0x40, 2, 0x66),
    )
    for flags, destination, command in cases:
        report = decode_frame(
            encode_frame(0xAB, destination, 0x2345, flags, command, payload)
        )
        assert settings_ack(report) is None


def test_car_charger_auto_rule_choices_and_unknown_rules() -> None:
    powers = ("car_to_station_power", "station_to_car_power")
    assert car_charger_fields(1, None) == powers
    assert car_charger_fields(1, [0]) == powers + ("auto_voltage",)
    assert car_charger_fields(1, []) == powers + (
        "car_to_station_voltage",
        "station_to_car_voltage",
    )
    assert car_charger_fields(1, [11]) == powers + (
        "car_to_station_voltage",
        "station_to_car_voltage",
    )
    assert car_charger_fields(2, None) == (
        "car_to_station_power",
        "car_to_station_voltage",
    )
    assert car_charger_fields(3, None) == (
        "station_to_car_power",
        "station_to_car_voltage",
    )
    assert car_charger_fields(255, []) == ()
    assert set(DETAILS["keyed_config"]["records"][0x0A]["mode_fields"]) == {
        "1_auto",
        "2_car_to_station",
        "3_station_to_car",
    }


def test_readback_is_immediate_then_bounded_to_eight_two_second_retries() -> None:
    expected = {"recharge": 80, "discharge": 30}
    stale = {"recharge": 85, "discharge": 25}
    assert confirm_readback([expected], expected) == (1, [])
    assert confirm_readback([stale, expected], expected) == (2, [2])
    attempts, delays = confirm_readback([stale] * 8 + [expected], expected)
    assert attempts == 9
    assert delays == [2] * 8
    attempts, delays = confirm_readback([stale] * 9 + [expected], expected)
    assert attempts is None
    assert delays == [2] * 8


def test_false_large_header_is_rejected_before_body_and_rescans_fragmented_valid_frame() -> None:
    answers = VECTORS["crc_known_answers"]
    false_header = bytes.fromhex(answers["false_large_header_hex"])
    valid = vector_frame("auth_start_frame_hex")
    stream = DumlStream()
    assert stream.feed(false_header[:2]) == []
    assert stream.feed(false_header[2:] + valid[:3]) == []
    packets = stream.feed(valid[3:])
    assert [packet["command"] for packet in packets] == [0x6A]
    assert packets[0]["sequence"] == 0x1001
    assert not stream.buffer


def test_unsupported_version_is_rejected_from_four_bytes_before_large_body() -> None:
    prefix = bytes.fromhex("55ff0b")
    false_header = prefix + bytes((crc8(prefix),))
    valid = vector_frame("auth_start_frame_hex")
    stream = DumlStream()
    assert stream.feed(false_header[:3]) == []
    packets = stream.feed(false_header[3:] + valid)
    assert [packet["command"] for packet in packets] == [0x6A]
    assert not stream.buffer


def test_client_declarations_require_prefix_length_and_ascii_hex() -> None:
    records = DETAILS["keyed_config"]["records"][0x0E]
    assert client_declaration_text(bytes.fromhex(records["client_rules_1_6_9_hex"])) == "1e00efffff3f"
    assert client_declaration_text(bytes.fromhex(records["client_rules_1_7_1_hex"])) == "1f00efffff7f"
    malformed = [
        bytes.fromhex("0c003166303065666666663766"),
        b"\x0b\x00" + b"1f00efffff7f",
        b"\x0c\x00" + b"1f00efffff7g",
        b"\x0c\x00" + b"1f00efffff7",
        b"\x0c\x00" + b"1f00efffff7\xff",
    ]
    for value in malformed:
        with pytest.raises(ValueError):
            client_declaration_text(value)


def test_display_timeout_171_set_vector_and_discrete_domains() -> None:
    current = b"".join(
        value.to_bytes(4, "little") for value in (1800, 60, 43200)
    ) + b"\x01"
    payload = build_display_timeout_set(current, "screen_timeout_seconds", 300)
    raw = encode_frame(2, 0xAB, 0x1007, 0x20, 0x63, payload)
    assert raw == vector_frame("display_timeout_set_frame_hex")
    records = parse_keyed_payload(payload)
    assert records[0x0C] == b"".join(
        value.to_bytes(4, "little") for value in (1800, 300, 43200)
    ) + b"\x01"
    assert client_declaration_text(records[0x0E]) == "1f00efffff7f"
    domains = DETAILS["keyed_config"]["records"][0x0C]["domains"]
    assert domains == {
        "device_timeout_seconds": [0, 1800, 3600, 10800, 18000, 43200],
        "screen_timeout_seconds": [0, 10, 30, 60, 300, 1800],
        "ac_timeout_seconds": [0, 1800, 3600, 10800, 18000, 43200],
    }
    for field, value in (
        ("device_timeout_seconds", 10),
        ("screen_timeout_seconds", 3600),
        ("ac_timeout_seconds", 300),
        ("unknown", 0),
    ):
        with pytest.raises(ValueError, match="unsupported timeout"):
            build_display_timeout_set(current, field, value)
    with pytest.raises(ValueError, match="record length"):
        build_display_timeout_set(current[:-1], "screen_timeout_seconds", 300)


def test_charger_get_set_vectors_use_nested_tags_and_preserve_tail() -> None:
    get_packet = decode_frame(vector_frame("charger_get_response_frame_hex"))
    status, records = parse_get_response(get_packet["payload"])
    assert status == 0
    current = records[0x0A]
    (reported,) = parse_charger_value(current)
    assert reported["tag"] == 0x100A
    assert reported["tail"] == b"\xaa\xbb\xcc"
    original_row = reported["row"]
    assert len(original_row) == 68
    assert int.from_bytes(original_row[25:29], "little") == 800

    payload = build_charger_set(current, 1000)
    raw = encode_frame(2, 0xAB, 0x1009, 0x20, 0x63, payload)
    assert raw == vector_frame("charger_set_frame_hex")
    updated_records = parse_keyed_payload(payload)
    (updated,) = parse_charger_value(updated_records[0x0A])
    assert updated["tag"] == 0x000A
    assert updated["tail"] == reported["tail"] == b"\xaa\xbb\xcc"
    updated_row = updated["row"]
    assert int.from_bytes(updated_row[25:29], "little") == 1000
    assert updated_row[:25] == original_row[:25]
    assert updated_row[29:] == original_row[29:]
    assert client_declaration_text(updated_records[0x0E]) == "1e00efffff3f"


def test_charger_nested_lengths_identities_and_bounds_are_strict() -> None:
    current = parse_keyed_payload(
        decode_frame(vector_frame("charger_get_response_frame_hex"))["payload"]
    )[0x0A]
    for malformed in (current[:-1], current + b"\x00", build_tlv(0x100A, bytes(64))):
        with pytest.raises(ValueError):
            parse_charger_value(malformed)
    with pytest.raises(ValueError, match="duplicate charger"):
        parse_charger_value(current + current)
    for watts in (99, 1801):
        with pytest.raises(ValueError, match="bounds"):
            build_charger_set(current, watts)


def test_tariff_set_vector_and_overnight_period() -> None:
    value = bytes.fromhex(VECTORS["tariff_periods_value_hex"])
    periods = parse_tariff_value(value)
    assert periods == [
        {
            "type": "peak",
            "recurrence": 2,
            "weekday_mask": 0x1F,
            "start": "07:00",
            "end": "11:30",
        },
        {
            "type": "off_peak",
            "recurrence": 1,
            "weekday_mask": 0x7F,
            "start": "23:00",
            "end": "06:00",
        },
    ]
    rows = [row for _tag, row in parse_tlvs(value)]
    assert build_tariff_value(rows) == value
    payload = build_keyed(
        [
            (0x16, build_tariff_value(rows)),
            (
                0x0E,
                bytes.fromhex(
                    DETAILS["keyed_config"]["records"][0x0E]["client_rules_1_6_9_hex"]
                ),
            ),
        ],
        1000,
    )
    raw = encode_frame(2, 0xAB, 0x100A, 0x20, 0x63, payload)
    assert raw == vector_frame("tariff_set_frame_hex")


def test_tariff_rejects_invalid_times_and_zero_length_inbound_and_outgoing() -> None:
    valid = parse_tlvs(bytes.fromhex(VECTORS["tariff_periods_value_hex"]))[0][1]
    mutations = []
    for offset, value in ((6, 24), (7, 60), (8, 24), (9, 60)):
        row = bytearray(valid)
        row[offset] = value
        mutations.append(bytes(row))
    equal = bytearray(valid)
    equal[8:10] = equal[6:8]
    mutations.append(bytes(equal))
    mutations.append(valid[:6] + b"\x00\x00\x00\x00")
    for row in mutations:
        with pytest.raises(ValueError):
            validate_period_row(row)
        with pytest.raises(ValueError):
            parse_tariff_value(build_tlv(0x0016, row))
        with pytest.raises(ValueError):
            build_tariff_value([row])


def test_report_rejects_partial_nested_records() -> None:
    payload = bytes.fromhex(VECTORS["battery_report_payload_hex"])
    for malformed in (payload[:-1], payload + b"\x00", payload[:20] + b"\x30\x20\xff\x00"):
        with pytest.raises(ValueError):
            parse_report(malformed)


def test_advertisement_matchers_are_model_and_bound_scoped() -> None:
    cases = (
        (SPEC, 0x08AA, bytes.fromhex("9410"), True),
        (SPEC, 0x08AA, bytes.fromhex("94f0aabbcc"), True),
        (SPEC, 0x08AA, bytes.fromhex("9400"), False),
        (SPEC, 0x08AA, bytes.fromhex("9710"), True),
        (SPEC, 0x08AA, bytes.fromhex("9810"), True),
        (SPEC, 0x08AA, bytes.fromhex("9110"), False),
        (SPEC, 0x08AA, bytes.fromhex("9e10"), False),
        (SPEC, 0x08AA, bytes.fromhex("a010"), False),
        (SPEC, 0x08AB, bytes.fromhex("9410"), False),
        (SPEC, 0x08AA, b"\x94", False),
        (ORIGINAL, 0x08AA, bytes.fromhex("9110"), True),
        (ORIGINAL, 0x08AA, bytes.fromhex("9100"), False),
        (ORIGINAL, 0x08AA, bytes.fromhex("9410"), False),
    )
    for spec, company, payload, expected in cases:
        assert advertisement_matches(spec, company, payload) is expected


def test_fff0_is_never_an_identity_matcher() -> None:
    for spec in (SPEC, ORIGINAL):
        identity = spec["device"]["identification"]
        assert FFF0 not in identity.get("service_uuids", [])
        for method in spec["device"]["discovery"]["methods"]:
            assert FFF0 not in method.get("ble", {}).get("service_uuids", [])
        assert any(service["uuid"] == FFF0 for service in spec["services"])


def test_gatt_selection_prefers_complete_layout_and_never_splits_services() -> None:
    preferred, alternate = DETAILS["gatt_selection"]["preference"]
    complete = {
        preferred["service"]: {preferred["notify"], preferred["write"]},
        alternate["service"]: {alternate["notify"], alternate["write"]},
    }
    assert select_gatt_layout(complete) == (
        preferred["service"],
        preferred["notify"],
        preferred["write"],
    )
    incomplete = dict(complete)
    incomplete[preferred["service"]] = {preferred["notify"]}
    assert select_gatt_layout(incomplete) == (
        alternate["service"],
        alternate["notify"],
        alternate["write"],
    )
    split = {
        preferred["service"]: {preferred["notify"]},
        "00001234-0000-1000-8000-00805f9b34fb": {preferred["write"]},
    }
    assert select_gatt_layout(split) is None


def test_all_consequential_operations_are_advanced_attended_and_ungeneric() -> None:
    policy = DETAILS["control_policy"]
    common = policy["common"]
    assert common["advanced"] is True
    assert common["attended"] is True
    assert common["generic_binding"] is False
    for name, operation in policy["operations"].items():
        assert operation["advanced"] is True, name
        assert operation["attended"] is True, name
        if name == "station_power_off":
            assert operation["declared"] is False
            continue
        assert operation["generic_binding"] is False, name
        assert operation["command"] == 0x63, name
        assert operation["advanced_reason"].strip(), name
    assert all(entity["platform"] != "switch" for entity in SPEC["entities"])
    assert SPEC["device"]["integration"] == "identify_only"


def test_no_firmware_cell_bms_or_unrecognized_semantics_are_claimed() -> None:
    assert "features" not in SPEC
    commands = DETAILS["command_catalogue"]
    assert set(commands) == {0x60, 0x61, 0x62, 0x63, 0x66, 0x6A}
    assert "no alarm semantics" in commands[0x66]["handling"]
    assert DETAILS["control_policy"]["firmware_update"]["declared"] is False
    for entity in SPEC["entities"]:
        assert "cell" not in entity["name"].lower()
        assert "hms" not in entity["name"].lower()


def test_original_profile_is_a_key_free_encrypted_boundary_not_plaintext() -> None:
    boundary = ORIGINAL["protocol_details"]["transport_boundary"]
    assert boundary["model_code"] == 0x91
    assert boundary["encryption_type"] == 0x06
    assert boundary["attributes"] == {"requests": 0x26, "responses": 0x86, "pushes": 0x06}
    assert ORIGINAL["device"]["integration"] == "identify_only"
    assert "entities" not in ORIGINAL
    assert "features" not in ORIGINAL
    assert "control" in ORIGINAL["protocol_details"]["excluded_operations"]
    text = ORIGINAL_PATH.read_text(encoding="utf-8").lower()
    assert not re.search(r"\b[0-9a-f]{64}\b", text), "unexpected AES-256 key material"
    assert not re.search(r"\b[0-9a-f]{32}\b", text), "unexpected fixed IV/key-like value"
    for code in (0x94, 0x97, 0x98):
        assert not advertisement_matches(ORIGINAL, 0x08AA, bytes((code, 0x10)))
    for code in (0x91, 0x9E):
        assert not advertisement_matches(SPEC, 0x08AA, bytes((code, 0x10)))


def test_model_scope_records_every_known_code_without_widening_support() -> None:
    models = DETAILS["model_scope"]["models"]
    assert set(models) == {0x91, 0x94, 0x97, 0x98, 0x9E}
    assert models[0x94]["scope"] == "implemented plaintext profile"
    assert models[0x97]["scope"] == "implemented plaintext profile"
    assert models[0x98]["scope"] == "implemented plaintext profile"
    assert "excluded" in models[0x91]["scope"]
    assert "excluded" in models[0x9E]["scope"]
    assert "Power 500" in ORIGINAL["remaining_unknowns"][-1]


def test_manual_links_are_model_specific_vendor_pdfs() -> None:
    expected = {
        "DJI_Power_2000": "Power 2000",
        "DJI_Power_1000_V2": "Power 1000 V2",
        "DJI_Power_1000_Mini": "Power 1000 Mini",
    }
    links = [entry for entry in SPEC["helpful_urls"] if entry.get("kind") == "manual"]
    assert len(links) == 3
    for entry in links:
        assert entry["url"].startswith("https://dl.djicdn.com/downloads/")
        assert entry["url"].endswith("_en.pdf")
        marker = next(marker for marker in expected if marker in entry["url"])
        assert expected[marker] in entry["description"]
        assert "verified" in entry["description"]
    original_manual = next(
        entry for entry in ORIGINAL["helpful_urls"] if entry.get("kind") == "manual"
    )
    assert "DJI_Power_1000_Power_500" in original_manual["url"]
    assert "original Power 1000" in original_manual["description"]
    assert "Power 500 BLE compatibility" in original_manual["description"]


def test_evidence_boundary_and_fixture_provenance_are_explicit() -> None:
    evidence = SPEC["evidence"]
    assert "RESEARCH.md" in evidence["evidence_boundary"]
    assert "protocol-verification.log" in evidence["evidence_boundary"]
    assert "DJI Home 1.7.5" in evidence["evidence_boundary"]
    assert "did not exist" not in evidence["evidence_boundary"]
    assert "was absent" not in evidence["evidence_boundary"]
    assert "108 tests" in evidence["public_implementation"]
    assert "102" in evidence["evidence_boundary"]
    assert "Entirely synthetic" in VECTORS["provenance"]
    assert "No captured private payload" in VECTORS["provenance"]
    assert SPEC["device"]["testing"]["status"] == "untested"
    assert ORIGINAL["device"]["testing"]["status"] == "untested"
    for path in (SPEC_PATH, ORIGINAL_PATH, ROOT / "docs" / "devices" / "dji-power-ble.md"):
        assert "/home/" not in path.read_text(encoding="utf-8")
