# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Proves the iRobot Roomba spec can be driven from the spec alone.

`device-specs/devices/irobot-roomba.yaml` documents three things a client has
to get exactly right before it can talk to a robot: the UDP-5678 discovery
exchange, the password-disclosure handshake on TLS 8883, and the JSON command
envelope published to the `cmd` topic. This module transcribes the consumer's
side of all three from the YAML using nothing but the standard library, and
holds the spec to it — the sibling of `test_kasa_spec.py` (raw-socket JSON)
and `test_wemo_spec.py` (SOAP).

The password handshake gets the most attention here for a reason. Published
implementations appear to slice the same reply at different offsets (roombapy
7, dorita980 13 or 9), and an earlier revision of the spec took that for three
framings and stated a "skip the non-printable bytes" rule. That rule fails on
the real reply, whose payload opens with the probe's magic echoed back — two
of those bytes are printable. dorita980's numbers are offsets into the reply
after a UTF-8 decode and re-encode; the test below performs that round trip and
shows all three land on raw byte 7.

None of this has been replayed against a robot. What it proves is that the
document is self-consistent and implementable, not that the protocol is
correct — for that, see koalazak/dorita980, which is where all of it came from.
"""

from __future__ import annotations

import json
from pathlib import Path

import pytest
import yaml

REPO_ROOT = Path(__file__).resolve().parent.parent
SPEC_PATH = REPO_ROOT / "device-specs" / "devices" / "irobot-roomba.yaml"

# A real-shaped Roomba password: leading colon, embedded colons, mixed case.
# Chosen to break any client that splits on ':' or trims the first character.
SAMPLE_PASSWORD = ":1:1486937829:gktkDoYpWaDxCfGh"


class NotDisclosing(ValueError):
    """The robot was not in password-disclosure mode. Retrying can work."""


class NotAReply(ValueError):
    """Whatever answered was not the robot's disclosure reply."""


class Truncated(ValueError):
    """The connection closed before the declared payload arrived."""


class UnsupportedModel(ValueError):
    """The robot answered that it cannot disclose locally. Retrying cannot.

    A distinct type rather than a message, because a test that accepts any
    `ValueError` cannot tell the two apart — which is exactly how the ordering
    bug this guards against survived its own test.
    """


@pytest.fixture(scope="module")
def spec() -> dict:
    return yaml.safe_load(SPEC_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def protocol(spec) -> dict:
    return spec["protocol_details"]["irobot_lan_protocol"]


@pytest.fixture(scope="module")
def commands(spec) -> dict:
    return spec["commands"]


@pytest.fixture(scope="module")
def entities(spec) -> list:
    return spec["entities"]


@pytest.fixture(scope="module")
def topics(spec) -> dict:
    return {entry["topic"]: entry for entry in spec["mqtt_topics"]}


# ── Reference implementation, transcribed from the spec ──────────────────────


def blid_from_hostname(hostname: str, prefixes: tuple[str, ...]) -> str:
    """`Roomba-<blid>` / `iRobot-<blid>` -> `<blid>`, per the discovery block.

    The spec is explicit that a datagram whose hostname carries neither prefix
    is not a robot: the broadcast reaches every host on the segment, so this
    filter is the difference between finding robots and finding the LAN.
    """
    if not hostname.startswith(prefixes):
        raise ValueError(f"not an iRobot announcement: {hostname!r}")
    return hostname.split("-", 1)[1]


def extract_password(reply: bytes, response_rules: dict) -> str:
    """The password-extraction rule, transcribed from `password_extraction`.

    Check the 0xf0 type byte, read only the payload the length byte declares,
    recognise the unsupported status, then take everything from the password
    offset to the end of the payload, cut at the first NUL.
    """
    header = response_rules["header_length"]
    # The sentinel FIRST, and the order is load-bearing: the unsupported reply
    # is seven bytes and `minimum_length` is eight, so a length check in front
    # of it swallows the one answer that must not be retried. The two failures
    # send the user to different places — hold the button again, versus stop
    # trying and use the account route — so collapsing them into "not in
    # disclosure mode" is worse than no check at all.
    unsupported = bytes.fromhex(response_rules["unsupported_reply_hex"])
    status_at = len(unsupported) - 1
    if reply == unsupported or (
        len(reply) > status_at
        and reply[2:status_at] == unsupported[2:status_at]
        and reply[status_at] == unsupported[status_at]
    ):
        raise UnsupportedModel("this model cannot disclose its password locally")
    if len(reply) < response_rules["minimum_length"]:
        raise NotDisclosing("robot is not in password-disclosure mode")
    if reply[0] != 0xF0:
        raise NotAReply(f"reply opens with {reply[0]:#04x}, not 0xf0")
    declared = reply[response_rules["length_byte_index"]]
    if len(reply) < header + declared:
        raise Truncated(
            f"reply declares {declared} payload bytes, carries {len(reply) - header}"
        )
    payload_end = header + declared
    credential = reply[response_rules["password_offset"] : payload_end]
    password = credential.split(b"\x00", 1)[0].decode("ascii")
    if not password:
        raise NotDisclosing("reply carries an empty password")
    return password


def build_reply(password: str, status: int = 0x00, trailing: bytes = b"") -> bytes:
    """A disclosure reply in the shape the spec documents.

    [0xf0][length] then the probe's magic echoed back, one status byte, the
    password, and `trailing` (NUL padding, say) inside the declared payload.
    """
    payload = bytes.fromhex("efcc3b29") + bytes([status]) + password.encode() + trailing
    return b"\xf0" + bytes([len(payload)]) + payload


def dorita980_view(raw: bytes) -> bytes:
    """What dorita980 slices: the reply after a UTF-8 decode and re-encode.

    Its socket is set to utf-8, so invalid bytes become U+FFFD, and its
    `new Buffer(data)` turns the string back into UTF-8 bytes.
    """
    return raw.decode("utf-8", errors="replace").encode("utf-8")


def render(command: dict, values: dict) -> str:
    """Render a command's `arguments` into the compact JSON that goes on the wire.

    `{name}` substitutes from `values`, typed by the declared parameter — the
    spec says `time` renders as a JSON number, not a string, and a client that
    quotes it sends something the robot will not read.
    """
    parameters = command.get("parameters") or {}
    out = {}
    for key, value in command["arguments"].items():
        if isinstance(value, str) and value.startswith("{") and value.endswith("}"):
            name = value[1:-1]
            declared = parameters[name]
            supplied = values[name]
            out[key] = int(supplied) if declared["type"] == "integer" else supplied
        else:
            out[key] = value
    return json.dumps(out, separators=(",", ":"))


# ── Discovery ────────────────────────────────────────────────────────────────


def test_discovery_probe_is_the_documented_datagram(protocol):
    """The probe is nine ASCII bytes to the broadcast address on 5678."""
    discovery = protocol["discovery"]
    assert discovery["destination"] == "255.255.255.255:5678"
    assert discovery["request"]["encoding"] == "string"
    assert discovery["request"]["payload"].encode() == b"irobotmcs"


def test_the_discovery_example_parses_and_yields_a_blid(protocol):
    """The published example must survive the parse the spec describes.

    An example that does not decode into the identity the spec says it carries
    is worse than no example: it is a test vector that lies.
    """
    discovery = protocol["discovery"]
    announcement = json.loads(discovery["response"]["example"])
    blid = blid_from_hostname(announcement["hostname"], ("Roomba-", "iRobot-"))
    assert blid == "3192000000000000"
    assert announcement["proto"] == "mqtt"


def test_every_documented_response_field_is_in_the_example(protocol):
    """The field list and the example are two statements of one payload."""
    discovery = protocol["discovery"]
    announcement = json.loads(discovery["response"]["example"])
    documented = {field["name"] for field in discovery["response"]["fields"]}
    missing = sorted(documented - set(announcement))
    assert not missing, f"documented but absent from the example: {missing}"


def test_a_non_robot_announcement_is_rejected(protocol):
    """The broadcast reaches every host; the hostname prefix is the filter."""
    with pytest.raises(ValueError):
        blid_from_hostname("printer-4f2a", ("Roomba-", "iRobot-"))


def test_the_discovery_method_agrees_with_the_protocol_block(spec, protocol):
    """The two places this exchange is written down must not drift apart.

    `device.discovery.methods` is the contract a generic scanner executes
    without reading a word of prose; `irobot_lan_protocol.discovery` is the
    byte-level description. Same datagram, stated twice — so a scanner built
    from the machine-readable half and a client built from the prose half have
    to end up sending the same thing.
    """
    methods = spec["device"]["discovery"]["methods"]
    udp = [m["udp_broadcast"] for m in methods if m["type"] == "udp_broadcast"]
    assert len(udp) == 1, "exactly one UDP broadcast method is expected"
    method = udp[0]

    host, _, port = protocol["discovery"]["destination"].rpartition(":")
    assert method["port"] == int(port)
    assert method["broadcast_address"] == host
    # The probe is the same nine bytes whether you read it as hex or as the
    # ASCII string — the hex form exists so a consumer never has to guess an
    # encoding.
    assert bytes.fromhex(method["probe_hex"]) == protocol["discovery"]["request"][
        "payload"
    ].encode()
    assert method["response_format"] == protocol["discovery"]["response"]["encoding"]
    # Robots answer; they do not beacon. A listen-only scanner finds nothing,
    # and saying otherwise here would tell one to skip the probe.
    assert method["passive_ok"] is False


def test_the_discovery_method_maps_identity_onto_real_fields(spec, protocol):
    """Every `json:` source the method names must exist in the example reply."""
    methods = spec["device"]["discovery"]["methods"]
    method = next(m["udp_broadcast"] for m in methods if m["type"] == "udp_broadcast")
    announcement = json.loads(protocol["discovery"]["response"]["example"])

    mapping = method["identity_mapping"]
    sources = [key["source"] for key in mapping["stable_keys"]]
    sources.append(mapping["display"]["source"])
    for source in sources:
        kind, _, name = source.partition(":")
        assert kind == "json", f"the reply is JSON, not {kind}: {source}"
        assert name in announcement, f"{source} is not a field of the reply"

    # The stable key is the hostname rather than `ip` or `mac`: the BLID lives
    # in it, and the BLID is what the MQTT username and the credential store
    # are keyed by. `robotname` is display only — the owner can rename it.
    assert sources[:-1] == ["json:hostname"]
    assert mapping["display"]["source"] == "json:robotname"


# ── Password disclosure ──────────────────────────────────────────────────────


def test_password_probe_is_the_documented_seven_bytes(protocol):
    """f0 05 ef cc 3b 29 00 — 0xf0, a length of 5, then five payload bytes."""
    request = protocol["password_disclosure"]["request"]
    probe = bytes.fromhex(request["payload_hex"])
    assert probe == b"\xf0\x05\xef\xcc\x3b\x29\x00"
    assert probe[0] == 0xF0
    assert probe[1] == len(probe) - 2, "the second byte is the payload length"


def test_every_observed_offset_is_the_same_byte(protocol):
    """roombapy's 7 and dorita980's 13 and 9 all name one position.

    dorita980 slices a UTF-8 round trip of the reply, not the raw bytes. Done
    here to a reply in the documented shape, its offsets land exactly where
    roombapy's raw offset does, so there is one framing and one offset.
    """
    rules = protocol["password_disclosure"]["response"]
    raw = build_reply(SAMPLE_PASSWORD)
    by_impl = {(e["implementation"], e["offset"]) for e in rules["observed_offsets"]}
    assert by_impl == {
        ("pschmitt/roombapy", 7),
        ("koalazak/dorita980", 13),
        ("koalazak/dorita980", 9),
    }, "the observed offsets changed; re-check them against the clients"
    assert raw[rules["password_offset"] :].decode() == SAMPLE_PASSWORD
    assert dorita980_view(raw)[13:].decode() == SAMPLE_PASSWORD
    assert dorita980_view(raw[2:])[9:].decode() == SAMPLE_PASSWORD
    assert rules["password_offset"] == 7


def test_the_rule_recovers_the_password(protocol):
    rules = protocol["password_disclosure"]["response"]
    assert extract_password(build_reply(SAMPLE_PASSWORD), rules) == SAMPLE_PASSWORD


def test_the_echoed_magic_does_not_leak_into_the_password(protocol):
    """The failure the old rule had: 3b 29 is ';)', which is printable.

    A client that skips non-printable bytes after the header stops at ';' and
    returns ';)' plus the status byte glued to the password. The spec names the
    echo so a client knows to step over it.
    """
    rules = protocol["password_disclosure"]["response"]
    raw = build_reply(SAMPLE_PASSWORD)
    assert raw[2:6] == bytes.fromhex(rules["echoed_magic_hex"])
    assert raw[4:6] == b";)"
    body = raw[2:]
    first_printable = next(i for i, b in enumerate(body) if 0x20 <= b < 0x7F)
    assert body[first_printable:].startswith(b";)"), "the old rule's failure"
    assert extract_password(raw, rules) == SAMPLE_PASSWORD


def test_the_whole_string_survives_extraction(protocol):
    """Roomba passwords start with ':' and contain ':' — nothing may be split.

    An extractor that trims the leading colon, or splits on one, produces a
    credential the broker rejects with no clue why.
    """
    rules = protocol["password_disclosure"]["response"]
    recovered = extract_password(build_reply(SAMPLE_PASSWORD), rules)
    assert recovered.startswith(":")
    assert recovered.count(":") == SAMPLE_PASSWORD.count(":")


def test_trailing_nulls_are_stripped(protocol):
    """Real replies pad; a padded password fails the broker's comparison."""
    rules = protocol["password_disclosure"]["response"]
    padded = build_reply(SAMPLE_PASSWORD, trailing=b"\x00\x00\x00")
    assert extract_password(padded, rules) == SAMPLE_PASSWORD


def test_bytes_past_the_declared_payload_are_not_password(protocol):
    """The length byte bounds the reply; a later read is not part of it."""
    rules = protocol["password_disclosure"]["response"]
    reply = build_reply(SAMPLE_PASSWORD) + b"0\x00"
    assert extract_password(reply, rules) == SAMPLE_PASSWORD


def test_a_reply_cut_short_is_not_a_shorter_password(protocol):
    rules = protocol["password_disclosure"]["response"]
    reply = build_reply(SAMPLE_PASSWORD)[:12]
    with pytest.raises(Truncated):
        extract_password(reply, rules)


def test_something_other_than_the_robot_is_refused(protocol):
    rules = protocol["password_disclosure"]["response"]
    with pytest.raises(NotAReply):
        extract_password(b"HTTP/1.1 400 Bad Request", rules)


def test_a_short_reply_is_the_not_in_disclosure_mode_case(protocol):
    """The failure a user actually hits: they did not hold HOME long enough."""
    rules = protocol["password_disclosure"]["response"]
    for length in range(rules["minimum_length"]):
        with pytest.raises(NotDisclosing):
            extract_password(b"\xf0" * length, rules)


def test_the_unsupported_reply_is_distinguished_from_a_password(protocol):
    """A model that cannot disclose says so; that is not a retryable failure.

    Asserted as a DISTINCT type, not merely "raises". The sentinel is seven
    bytes and the minimum length is eight, so checking length first makes this
    branch unreachable — and a test that accepted any ValueError would keep
    passing while every client copied from this reference sent users into
    futile button retries. A longer reply with the same status byte is the
    same answer.
    """
    rules = protocol["password_disclosure"]["response"]
    unsupported = bytes.fromhex(rules["unsupported_reply_hex"])
    with pytest.raises(UnsupportedModel):
        extract_password(unsupported, rules)
    with pytest.raises(UnsupportedModel):
        extract_password(build_reply("", status=0x03, trailing=b"\x00"), rules)


def test_the_sentinel_is_shorter_than_the_minimum_length(protocol):
    """The reason the check order matters, pinned as a fact about the spec.

    If a later revision made the sentinel eight bytes or longer, the ordering
    would stop being load-bearing and the comment in `extract_password` would
    become misleading. This fails when that day comes.
    """
    rules = protocol["password_disclosure"]["response"]
    sentinel = bytes.fromhex(rules["unsupported_reply_hex"])
    assert len(sentinel) < rules["minimum_length"], (
        "the sentinel is no longer shorter than minimum_length — re-read the "
        "ordering comment in extract_password, it may no longer be needed"
    )


def test_the_sentinel_is_the_echo_with_the_unsupported_status(protocol):
    rules = protocol["password_disclosure"]["response"]
    sentinel = bytes.fromhex(rules["unsupported_reply_hex"])
    assert sentinel[2:6] == bytes.fromhex(rules["echoed_magic_hex"])
    assert sentinel[6] == 0x03
    assert rules["password_offset"] == 2 + len(rules["echoed_magic_hex"]) // 2 + 1


def test_the_setup_steps_state_the_same_extraction(spec, protocol):
    """The button method's prose, credential notes and client step say it too.

    A setup wizard renders those, not the protocol block. When the protocol
    block was corrected they still said "drop the leading non-printable
    bytes", the rule that returns ';)' glued to the password.
    """
    rules = protocol["password_disclosure"]["response"]
    method = next(
        m for m in spec["device"]["setup"]["methods"] if "issues_credentials" in m
    )
    texts = [
        method["description"],
        method["issues_credentials"]["password"]["notes"],
        *(step["action"] for step in method["steps"] if step["actor"] == "client"),
    ]
    for text in texts:
        assert "leading non-printable" not in text, text
    offset = str(rules["password_offset"])
    assert offset in method["description"]
    assert offset in method["issues_credentials"]["password"]["notes"]
    assert any(
        offset in step["action"] and "NUL" in step["action"]
        for step in method["steps"]
        if step["actor"] == "client"
    )


def test_the_tls_cipher_limitation_is_stated(protocol):
    """A client on a modern TLS stack cannot reach some robots at all.

    Stated in the spec because the symptom (handshake failure) is
    indistinguishable from an unreachable robot, and a client that reports the
    wrong one sends the user hunting for a network fault that is not there.
    """
    tls = protocol["password_disclosure"]["tls"]
    assert "AES128-SHA256" in tls["cipher_note"]
    assert "self-signed" in tls["certificate"]


# ── Commands ─────────────────────────────────────────────────────────────────


def test_every_command_renders_its_published_example(commands):
    """`example_body` is what a consumer diffs against when the robot says no.

    Rendering the arguments must reproduce it byte for byte, including `time`
    as a JSON number — a quoted timestamp is the exact bug this catches.
    """
    for name, command in commands.items():
        expected = command["example_body"]
        # The epoch in every published example, read back out of the example
        # itself so the two cannot drift apart.
        epoch = json.loads(expected)["time"]
        assert render(command, {"time": epoch}) == expected, (
            f"command {name!r} does not render its own example_body"
        )


def test_the_time_argument_is_a_number_not_a_string(commands):
    """The robot rejects payloads whose clock it cannot read."""
    for name, command in commands.items():
        rendered = json.loads(command["example_body"])
        assert isinstance(rendered["time"], int), (
            f"command {name!r} renders `time` as {type(rendered['time'])}"
        )
        assert command["parameters"]["time"]["type"] == "integer"


def test_every_command_publishes_to_a_declared_topic(commands, topics):
    """A command whose topic is not in `mqtt_topics` reaches nothing."""
    for name, command in commands.items():
        assert command["transport"] == "mqtt"
        topic = command["path"]
        assert topic in topics, f"command {name!r} publishes to undeclared {topic!r}"
        assert topics[topic]["direction"] == "publish", (
            f"command {name!r} publishes to {topic!r}, declared as "
            f"{topics[topic]['direction']}"
        )


def test_the_envelope_is_the_same_shape_for_every_command(commands):
    """One envelope, one parser. A command that varies it is a special case
    the consumer has to learn about from prose rather than from the spec."""
    for name, command in commands.items():
        assert list(command["arguments"]) == ["command", "time", "initiator"], (
            f"command {name!r} has a different envelope shape"
        )
        assert command["arguments"]["initiator"] == "localApp"
        assert command["arguments"]["command"] == name or name == "clean"


# ── Entities ─────────────────────────────────────────────────────────────────


def test_every_button_binds_a_real_command(entities, commands):
    """A role map that resolves nowhere is a dead control drawn on screen."""
    buttons = [e for e in entities if e["platform"] == "button"]
    assert buttons, "the mission controls are the point of this spec"
    for entity in buttons:
        assert set(entity["commands"]) == {"press"}
        target = entity["commands"]["press"]
        assert target in commands, (
            f"{entity['name']}: press binds {target!r}, which is undeclared"
        )


def test_delta_is_where_settings_go_not_where_state_comes_from(topics, entities):
    """dorita980 and roombapy both PUBLISH settings to `delta`.

    An earlier revision declared it a subscription and bound every reading to
    it, so a consumer following the spec subscribed to a topic the robot only
    reads.
    """
    assert topics["delta"]["direction"] == "publish"
    assert all(e.get("state_topic") != "delta" for e in entities)
    assert topics["#"]["direction"] == "subscribe"


def test_every_stateful_entity_reads_a_declared_field(entities, topics):
    """A sensor's dotted path must name a field the topic says it carries.

    The two halves are written in different blocks and nothing but this
    connects them: a typo in the path yields an entity that renders forever as
    'unknown', which reads as a broken robot rather than a broken spec.
    """
    stateful = [e for e in entities if "state_topic" in e]
    assert stateful, "battery and mission state are the readings that matter"
    for entity in stateful:
        topic = topics[entity["state_topic"]]
        declared = {field["name"] for field in topic["payload_format"]["fields"]}
        path = entity["state_mapping"]["value"]
        assert path in declared, (
            f"{entity['name']}: state path {path!r} is not a documented field "
            f"of {entity['state_topic']!r}"
        )


def test_buttons_carry_no_state_binding(entities):
    """Statelessness is the honest description of a keypress.

    schema.json enforces this; restated here because the Roomba is exactly the
    device someone would be tempted to model as a switch, and the reason not to
    is worth having written down: `clean` has no readable inverse, and the
    robot's actual state is a phase string with eight values.
    """
    state_keys = {"state_topic", "state_command", "state_path", "state_mapping"}
    for entity in entities:
        if entity["platform"] != "button":
            continue
        assert not (state_keys & set(entity)), (
            f"{entity['name']}: a button must not bind state"
        )


# ── The honest-limits blocks ─────────────────────────────────────────────────


def test_the_cloud_block_records_what_blocking_it_costs(spec):
    """The hosts list is what a firewall guide is built from, and the
    failure_mode is what stops a reader from blocking the wrong thing."""
    cloud = spec["cloud"]
    assert cloud["required"] is False
    assert cloud["hosts"], "a blocklist needs hosts"
    assert "firmware" in cloud["failure_mode"]
    for endpoint in cloud["endpoints"]:
        assert endpoint["verification"] == "reported", (
            "nothing here was captured by this project"
        )


def test_the_dud_generation_is_declared_as_a_variant(spec):
    """The 2025 models have no local broker; a spec that omits that reads as
    coverage it does not have."""
    variants = spec["device"]["variants"]
    duds = [v for v in variants if "105" in v["model"]]
    assert duds, "the V4 generation must be named"
    assert any("8883" in c for c in duds[0]["characteristics"])


def test_the_spec_names_its_consumer_side_handler(spec):
    """The session is code, not YAML, so the spec has to say whose code.

    A consumer cannot render an MQTT session, a subscription and a push state
    stream out of a document the way it renders an HTTP request. Naming a
    handler is how the registry says "there is a code path for this" without
    anyone hardcoding a device-to-handler map — and a rename that silently
    unhooks the handler is exactly what this pins.
    """
    assert spec["protocol_handler"] == "roomba_mqtt"


def test_dorita980_is_credited_as_the_source(spec):
    """The protocol is koalazak's work, and the spec says so in the two places
    a machine reads: the openness block and the first helpful_urls entry."""
    openness = spec["device"]["openness"]
    assert openness["source_code"] == "https://github.com/koalazak/dorita980"
    assert openness["license"] == "MIT"
    assert openness["reverse_engineered"] is True
    first = spec["helpful_urls"][0]
    assert "dorita980" in first["url"]
