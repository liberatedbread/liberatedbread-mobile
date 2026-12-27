# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Tests for scripts/_lan_dns.py: names from the devices, and names from the router.

Both sides of every conversation run here, on loopback. ``lan`` below makes the
answers, so it writes DNS by hand rather than with the code it is testing.
"""

from __future__ import annotations

import socket
import struct
import threading
from collections.abc import Callable, Iterator

import pytest

import _lan_dns as dns

ROBOT = "iRobot-3192000000000001"
KIND = "_amzn-alexa._tcp.local."


def _name(text: str) -> bytes:
    return b"".join(bytes([len(p)]) + p for p in text.rstrip(".").encode().split(b".")) + b"\0"


def _record(name: bytes, kind: int, body: bytes) -> bytes:
    return name + struct.pack(">HHIH", kind, 0x8001, 120, len(body)) + body


def _message(*records: bytes, asked: tuple[bytes, ...] = ()) -> bytes:
    questions = b"".join(name + struct.pack(">2H", dns.PTR, 1) for name in asked)
    return struct.pack(">6H", 0, 0x8400, len(asked), len(records), 0, 0) + questions + b"".join(records)


def _asked(data: bytes) -> list[tuple[str, int]]:
    """A query's questions as (name in lower case, type)."""
    out, at = [], 12
    for _ in range(struct.unpack(">H", data[4:6])[0]):
        name, at = dns.read_name(data, at)
        out.append((name.lower(), struct.unpack(">H", data[at : at + 2])[0]))
        at += 4
    return out


@pytest.fixture
def server() -> Iterator[Callable]:
    """Start something that answers each datagram with ``reply(data)``, if that is not None."""
    socks: list[socket.socket] = []

    def start(reply: Callable[[bytes], bytes | None]) -> int:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.bind(("127.0.0.1", 0))
        socks.append(s)

        def serve() -> None:
            while True:
                try:
                    data, who = s.recvfrom(9000)
                except OSError:
                    return
                if (answer := reply(data)) is not None:
                    s.sendto(answer, who)

        threading.Thread(target=serve, daemon=True).start()
        return s.getsockname()[1]

    yield start
    for s in socks:
        s.close()


# ---------------------------------------------------------------- the messages


def test_a_name_can_point_at_an_earlier_one():
    """Every real answer is packed like this: the type once, then references to it."""
    head = struct.pack(">6H", 0, 0x8400, 0, 2, 0, 0)
    kind = _name(KIND)
    to_kind = struct.pack(">H", 0xC000 | len(head))
    first = _record(kind, dns.PTR, bytes([len(ROBOT)]) + ROBOT.encode() + to_kind)
    second = _record(to_kind, dns.PTR, b"\x05other" + to_kind)
    assert dns.records(head + first + second) == [
        (KIND, dns.PTR, f"{ROBOT}.{KIND}"),
        (KIND, dns.PTR, f"other.{KIND}"),
    ]


def test_each_kind_of_record_is_read():
    data = _message(
        _record(_name("Robot.local"), dns.A, socket.inet_aton("192.168.1.50")),
        _record(_name("x.local"), dns.SRV, struct.pack(">3H", 0, 0, 8883) + _name("Robot.local")),
        _record(_name("x.local"), dns.TXT, b"\x05Id=42\x04id=7\x04flag"),
        _record(_name("x.local"), 28, b"\0" * 16),  # IPv6, which nothing here uses
    )
    assert dns.records(data) == [
        ("robot.local.", dns.A, "192.168.1.50"),
        ("x.local.", dns.SRV, ("Robot.local.", 8883)),
        ("x.local.", dns.TXT, {"id": "42", "flag": ""}),
    ]


@pytest.mark.parametrize("data", [
    b"",
    b"\x00\x01",
    b"M-SEARCH * HTTP/1.1\r\n\r\n",
    struct.pack(">6H", 0, 0x8400, 0, 1, 0, 0) + b"\xc0\x0c" * 9,  # a name that points at itself
    _message(_record(_name("a.local"), dns.PTR, b"\xc0")),
    _message(_record(_name("a.local"), dns.PTR, b"\x9f" + b"\xff" * 200)),  # no label is that long
    _message(_record(_name("a.local"), dns.A, b"\x01")),
    _message(_record(_name("a.local"), dns.SRV, b"\x01")),
    b"\xff" * 700,
])  # fmt: skip
def test_nothing_a_device_sends_stops_the_scan(data):
    assert dns.records(data) == []


def test_what_came_before_the_damage_still_counts():
    good = _record(_name("robot.local"), dns.A, socket.inet_aton("192.168.1.50"))
    assert dns.records(_message(good, good)[:-7]) == [("robot.local.", dns.A, "192.168.1.50")]


# ----------------------------------------------------------- asking the devices


def test_a_device_is_asked_by_itself_and_followed_up(server, monkeypatch):
    """The way past a firewall that drops multicast, with a type no spec has claimed.

    This device sends the bare minimum: its types when asked for them, then each
    detail only when asked for that. It also ignores everything the first time.
    """
    full, seen = f"{ROBOT}.{KIND}", []
    answers = {
        (dns.ALL_TYPES, dns.PTR): _record(_name(dns.ALL_TYPES), dns.PTR, _name(KIND)),
        (KIND, dns.PTR): _record(_name(KIND), dns.PTR, _name(full)),
        (full.lower(), dns.SRV): _record(
            _name(full), dns.SRV, struct.pack(">3H", 0, 0, 8080) + _name(f"{ROBOT}.local")
        ),
        (full.lower(), dns.TXT): _record(_name(full), dns.TXT, b"\x05a=One"),
    }

    def robot(data: bytes) -> bytes | None:
        asked = _asked(data)
        first_time = not set(asked) & set(seen)
        seen.extend(asked)
        records = [answers[q] for q in asked if q in answers]
        return None if first_time or not records else _message(*records)

    monkeypatch.setattr(dns, "MDNS", ("224.0.0.251", server(robot)))
    monkeypatch.setattr(dns, "AGAIN", 0.1)
    (found,) = dns.browse(["_Other._tcp.local."], 1.0, "127.0.0.1", {"127.0.0.1"})
    assert (found.service_type, found.name) == (KIND, ROBOT)
    assert (found.hostname, found.address, found.port) == (f"{ROBOT}.local.", "127.0.0.1", 8080)
    assert found.txt == {"a": "One"}
    assert ("_other._tcp.local.", dns.PTR) in seen


def test_a_router_that_repeats_announcements_is_not_taken_for_the_device(server, monkeypatch):
    full = f"{ROBOT}.{KIND}"
    everything = _message(
        _record(_name(KIND), dns.PTR, _name(full)),
        _record(_name(full), dns.SRV, struct.pack(">3H", 0, 0, 8080) + _name(f"{ROBOT}.local")),
        _record(_name(full), dns.TXT, b"\0"),
        _record(_name(f"{ROBOT}.local"), dns.A, socket.inet_aton("192.168.1.50")),
    )
    monkeypatch.setattr(dns, "MDNS", ("224.0.0.251", server(lambda _data: everything)))
    (found,) = dns.browse([KIND], 0.3, "127.0.0.1", {"127.0.0.1"})
    assert found.address == "192.168.1.50"


# ------------------------------------------------------------ asking the router


def _ip(name: str) -> str:
    return ".".join(reversed(name.split(".")[:4]))


def test_the_router_knows_the_names_of_sleeping_devices(server, monkeypatch):
    """One that loses a third of the questions, as a real one does when they come too fast."""
    leases = {"192.168.1.50": "Roomba-3192.lan", "192.168.1.51": "tv.fritz.box"}
    count, asked_for = [0], []

    def router(data: bytes) -> bytes | None:
        count[0] += 1
        if count[0] % 3 == 0:
            return None
        ((name, _),) = _asked(data)
        asked_for.append(_ip(name))
        found = leases.get(_ip(name))
        return _message(*([_record(_name(name), dns.PTR, _name(found))] if found else []), asked=(_name(name),))

    monkeypatch.setattr(dns, "DNS_PORT", server(router))
    everyone = [f"192.168.1.{i}" for i in range(1, 100)]
    got = dict(dns.reverse(["127.0.0.1"], everyone, 8))
    assert got == {"192.168.1.50": "Roomba-3192", "192.168.1.51": "tv"}
    assert sorted(asked_for) == sorted(everyone)  # each answered once, and none asked again after that


def test_a_router_without_dns_only_costs_the_time_given(monkeypatch, server):
    monkeypatch.setattr(dns, "DNS_PORT", server(lambda _data: None))
    before = dns.time.monotonic()
    assert list(dns.reverse(["127.0.0.1"], ["192.168.1.50"], 0.5)) == []
    assert dns.time.monotonic() - before < 1.5
