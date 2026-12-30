# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""The Quin pill boxes: alarm bytes a medication reminder depends on."""

from pathlib import Path

import yaml

DEVICES = Path(__file__).resolve().parents[1] / "device-specs" / "devices"


def load(name):
    return yaml.safe_load((DEVICES / f"{name}.yaml").read_text(encoding="utf-8"))


def build(command, **values):
    """Fill a command's template the way a client does."""
    out = []
    for element in command.get("value") or command["template"]:
        if isinstance(element, str):
            name = element.strip("{}")
            element = values[name] - command["parameters"][name].get("value_offset", 0)
        out.append(element)
    return bytes(out)


def test_a_daily_alarm_is_the_general_one_with_repeat_filled_in():
    commands = load("quin-pillcalendar")["commands"]
    when = dict(slot=2, year=2026, month=9, day=27, hour=20, minute=0)
    daily = build(commands["set_daily_alarm"], **when)
    assert daily == bytes.fromhex(commands["set_daily_alarm"]["example_body"])
    assert daily == build(commands["set_alarm_slot"], enabled=1, repeat=1, **when)


def test_a170_weekday_bits_agree_with_the_list_by_index():
    repeat = load("quin-pillcalendar")["protocol_details"]["repeat_byte"]
    bits = repeat["weekday_bits"]
    assert next(iter(bits)) == "sunday"
    assert list(bits.values()) == repeat["weekday_bits_by_index"]
    # Bit 0 means every day, so no weekday may use it, and none may overlap.
    values = [int(b, 16) for b in bits.values()]
    assert sum(values) == 0xFE
    assert all(v & 1 == 0 for v in values)


def test_the_alarm_editors_name_commands_and_fields_that_exist():
    for name in ("quin-pillcalendar", "quin-a1281"):
        spec = load(name)
        editor = spec["scheduling"]["storage"]["editor"]
        commands = spec["commands"]
        assert editor["readable"] is False
        assert set(editor["send_first"]) <= set(commands)
        assert editor["clear_command"] in commands
        fields = set(commands[editor["set_command"]]["parameters"])
        for field in editor["user_fields"]:
            assert field in fields or {f"{field}_{n}" for n in range(1, 7)} <= fields


def test_a1281_requests_state_their_own_length():
    """The length field is the whole frame, so a wrong template shows up here."""
    commands = load("quin-a1281")["commands"]
    for name, command in commands.items():
        frame = command.get("value") or command["template"]
        assert frame[:3] == [0x23] * 3, name
        assert frame[3] == (2 if name.startswith("query_") else 1), name
        assert frame[5] * 256 + frame[6] == len(frame), name


def test_a1281_alarm_frames():
    commands = load("quin-a1281")["commands"]
    values = {f"{f}_{n}": 0 for f in ("hour", "minute", "enabled") for n in range(1, 7)}
    assert build(commands["set_alarms"], **values) == bytes(
        commands["clear_all_alarms"]["value"]
    )
    values.update(hour_1=8, minute_1=30, enabled_1=1, hour_2=20, enabled_2=1)
    assert build(commands["set_alarms"], **values) == bytes.fromhex(
        commands["set_alarms"]["example_body"]
    )


def test_a1281_clock_example():
    command = load("quin-a1281")["commands"]["set_clock"]
    assert build(command, hour=14, minute=5, second=9) == bytes.fromhex(
        command["example_body"]
    )


def test_advisories_say_that_volume_off_silences_every_reminder():
    for name, off_label in (("quin-pillcalendar", "off"), ("quin-a1281", "silent")):
        spec = load(name)
        detail = " ".join(spec["device"]["safety_advisory"]["detail"].split())
        assert "silences every reminder" in detail, name
        volume = spec["commands"]["set_ring_volume"]["parameters"]["volume"]
        assert volume["labels"][0] == off_label, name
        assert f"set_ring_volume {volume['min']}" in detail, name
