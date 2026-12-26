"""`keep_alive`: every entry can be sent, and its trigger can arrive."""

from pathlib import Path

import pytest
import yaml
from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parents[1] / "device-specs"
LOADER = getattr(yaml, "CSafeLoader", yaml.SafeLoader)
SPECS = {
    path.stem: spec
    for path in sorted((ROOT / "devices").glob("*.yaml"))
    if "keep_alive" in (spec := yaml.load(path.read_text(encoding="utf-8"), Loader=LOADER))
}
ENTRIES = [
    pytest.param(spec, entry, id=f"{name}-{i}")
    for name, spec in SPECS.items()
    for i, entry in enumerate(spec["keep_alive"])
]
SCHEMA = yaml.safe_load((ROOT / "schema.json").read_text(encoding="utf-8"))
ITEM = Draft202012Validator({"$defs": SCHEMA["$defs"], **SCHEMA["properties"]["keep_alive"]})


def characteristic(spec, uuid):
    return next(c for s in spec["services"] for c in s["characteristics"] if c["uuid"] == uuid)


@pytest.mark.parametrize(("spec", "entry"), ENTRIES)
def test_the_command_can_be_sent_unattended(spec, entry):
    target = characteristic(spec, entry["characteristic"])
    assert {"write", "write_without_response"} & set(target["properties"])
    if "value" in entry:
        return
    command = target["commands"][entry["command"]]
    assert not command.get("advanced")
    if "value" not in command:
        blanks = {b[1:-1] for b in command["template"] if isinstance(b, str)}
        for name in blanks:
            parameter = command["parameters"][name]
            assert "auto" in parameter or "default" in parameter, name


@pytest.mark.parametrize(("spec", "entry"), ENTRIES)
def test_the_trigger_can_arrive(spec, entry):
    if "on_notify" in entry:
        source = characteristic(spec, entry["on_notify"]["characteristic"])
        assert {"notify", "indicate"} & set(source["properties"])


def test_jlx_answers_every_captured_request_and_nothing_else():
    spec = SPECS["jlx-laser-distance-meter"]
    answers = {
        bytes(e["on_notify"]["starts_with"]).decode(): e["command"] for e in spec["keep_alive"]
    }
    assert answers == {"Ztest01": "init", "Ztest02": "link_keepalive"}
    captured = spec["protocol_details"]["test_vectors"]["notifications"]
    for prefix in answers:
        answered = [v for v in captured if bytes.fromhex(v["hex"]).startswith(prefix.encode())]
        assert answered == [v for v in captured if v.get("control") == prefix]
    assert sum(v.get("control") == "Ztest02" for v in captured) == 6


def test_an_entry_has_exactly_one_trigger():
    uuid = "0000f151-0000-1000-8000-00805f9b34fb"
    entry = {"characteristic": uuid, "command": "ping"}
    notify = {"characteristic": uuid, "starts_with": [1]}
    assert not ITEM.is_valid([entry])
    assert not ITEM.is_valid([{**entry, "every_ms": 1, "on_notify": notify}])
    assert ITEM.is_valid([{**entry, "every_ms": 1}])
    assert ITEM.is_valid([{**entry, "on_notify": notify}])


def test_an_entry_sends_a_command_or_literal_bytes():
    entry = {"characteristic": "0000f151-0000-1000-8000-00805f9b34fb", "every_ms": 1}
    assert not ITEM.is_valid([entry])
    assert not ITEM.is_valid([{**entry, "command": "ping", "value": [0]}])
    assert ITEM.is_valid([{**entry, "value": [0]}])
