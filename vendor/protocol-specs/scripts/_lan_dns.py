#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Just enough DNS to learn what the devices on a network call themselves.

``browse`` asks the devices over mDNS, and ``reverse`` asks a router what it
calls each address. Both need only the standard library, so that a scan works
without installing anything.
"""

from __future__ import annotations

import ipaddress
import select
import socket
import struct
import time
from collections.abc import Callable, Iterable, Iterator

from _lan_discovery import ServiceRecord

A, PTR, TXT, SRV = 1, 12, 16, 33
MDNS = ("224.0.0.251", 5353)
DNS_PORT = 53
ALL_TYPES = "_services._dns-sd._udp.local."  # asks a device which service types it has
AGAIN = 2.0  # seconds until a question is repeated. Wi-Fi loses broadcasts, and sleepy devices miss them
AT_ONCE = 40  # questions in one go. A home router has room for about a hundred, and drops the rest


def send(s: socket.socket, data: bytes, to: tuple[str, int]) -> None:
    try:
        s.sendto(data, to)
    except OSError:
        pass  # no route to this one from here; the others are still asked


def replies(
    socks: list[socket.socket], seconds: float, ask: Callable[[], None]
) -> Iterator[tuple[bytes, str]]:
    """Ask, ask again every AGAIN seconds, and pass on each reply and who sent it."""
    due = time.monotonic()
    end = due + seconds
    ask()
    while (now := time.monotonic()) < end:
        if now >= due + AGAIN:
            due += AGAIN
            ask()
        for s in select.select(socks, [], [], max(min(due + AGAIN, end) - now, 0))[0]:
            try:
                data, (ip, _) = s.recvfrom(65535)
            except OSError:
                continue  # an ICMP error for some other question
            yield data, ip


# ------------------------------------------------------------------ the messages


def question(*names: str, kind: int = PTR, recurse: bool = False) -> bytes:
    out = struct.pack(">6H", 0, 0x0100 if recurse else 0, len(names), 0, 0, 0)
    for name in names:
        for part in name.rstrip(".").encode().split(b"."):
            out += bytes([len(part)]) + part
        out += b"\0" + struct.pack(">2H", kind, 1)
    return out


def read_name(data: bytes, at: int) -> tuple[str, int]:
    """The name at *at*, and where what follows it starts. Names point back at earlier ones."""
    labels, after = [], 0
    for _ in range(128):  # so that a name pointing at itself ends too
        size = data[at]
        if size >= 0xC0:
            after = after or at + 2
            at = (size & 0x3F) << 8 | data[at + 1]
        elif size > 63:
            raise ValueError("a label can't be that long")
        elif size:
            labels.append(data[at + 1 : at + 1 + size].decode("utf-8", "replace"))
            at += 1 + size
        else:
            return ".".join(labels) + ".", after or at + 1
    raise ValueError("a name without an end")


def _txt(body: bytes) -> dict[str, str]:
    """A TXT record's pairs. Keys ignore case, and the first of two equal ones counts (RFC 6763)."""
    out: dict[str, str] = {}
    while body:
        item, body = body[1 : 1 + body[0]], body[1 + body[0] :]
        key, _, value = item.decode("utf-8", "replace").partition("=")
        out.setdefault(key.lower(), value)
    return out


def records(data: bytes) -> list[tuple[str, int, object]]:
    """A message's records as (name in lower case, type, value), as far as it can be read."""
    out: list[tuple[str, int, object]] = []
    try:
        asked, *found = struct.unpack(">4H", data[4:12])
        at = 12
        for _ in range(asked):
            at = read_name(data, at)[1] + 4
        for _ in range(sum(found)):
            name, at = read_name(data, at)
            kind, _class, _ttl, size = struct.unpack(">HHIH", data[at : at + 10])
            at += 10
            body = data[at : at + size]
            if kind == A:
                out.append((name.lower(), kind, socket.inet_ntoa(body)))
            elif kind == PTR:
                out.append((name.lower(), kind, read_name(data, at)[0]))
            elif kind == TXT:
                out.append((name.lower(), kind, _txt(body)))
            elif kind == SRV:
                port = struct.unpack(">H", body[4:6])[0]
                out.append((name.lower(), kind, (read_name(data, at + 6)[0], port)))
            at += size
    except (IndexError, ValueError, OSError, struct.error):
        pass  # cut short, or not DNS at all
    return out


# --------------------------------------------------------------- asking the devices


def _group_member(me: str) -> socket.socket:
    """The socket that talks to everybody on the network *me* is on, and hears what they announce."""
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(me))
    for share in ("SO_REUSEADDR", "SO_REUSEPORT"):  # with avahi, or whatever else is listening
        if hasattr(socket, share):
            s.setsockopt(socket.SOL_SOCKET, getattr(socket, share), 1)
    try:
        s.bind(("", MDNS[1]))
        group = socket.inet_aton(MDNS[0]) + socket.inet_aton(me)
        s.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, group)
    except OSError:
        pass  # somebody keeps the port to themselves; answers sent straight to us still arrive
    return s


def browse(types: Iterable[str], seconds: float, me: str, direct: set[str]) -> list[ServiceRecord]:
    """What devices announce: the *types* given, and any other type they say they have.

    Everybody is asked at once, and every address in *direct* by itself as well. A
    firewall on this computer drops an answer from an address it never saw us ask.
    """
    wanted = {t.lower() for t in types}
    found: dict[tuple[str, str], str] = {}  # (type, full name) -> who told us
    details: dict[tuple[str, int], object] = {}
    addresses: dict[str, list[str]] = {}
    asked: set[tuple[str, int, str]] = set()

    def ask() -> None:
        asked.clear()  # what got no answer since the last time is asked again
        names = sorted(wanted | {ALL_TYPES})
        for i in range(0, len(names), AT_ONCE):
            packet = question(*names[i : i + AT_ONCE])
            send(everybody, packet, MDNS)
            for ip in sorted(direct):
                send(s, packet, (ip, MDNS[1]))

    def follow_up(name: str, kind: int, ip: str) -> None:
        if (name, kind, ip) not in asked:
            asked.add((name, kind, ip))
            send(s, question(name, kind=kind), (ip, MDNS[1]))

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s, _group_member(me) as everybody:
        for data, ip in replies([s, everybody], seconds, ask):
            new = []
            for name, kind, value in records(data):
                if kind == PTR and name == ALL_TYPES:
                    if value.lower() not in wanted:
                        wanted.add(value.lower())
                        follow_up(value.lower(), PTR, ip)
                elif kind == PTR and name in wanted:
                    found[name, value] = ip
                    new.append(value)
                elif kind == A:
                    addresses.setdefault(name, []).append(value)
                elif kind in (SRV, TXT):
                    details[name, kind] = value
            for full in new:  # most devices send these along
                for kind in (SRV, TXT):
                    if (full.lower(), kind) not in details:
                        follow_up(full, kind, ip)

    out = []
    for (kind, full), ip in found.items():
        host, port = details.get((full.lower(), SRV), ("", 0))
        own = addresses.get(host.lower(), [])
        # A router that repeats mDNS between networks answers for the device behind it.
        address = ip if ip in own or not own else own[0]
        txt = details.get((full.lower(), TXT), {})
        out.append(ServiceRecord(full[: -len(kind) - 1], kind, host, address, port, txt))
    return out


# ---------------------------------------------------------------- asking the router


def reverse(servers: Iterable[str], ips: Iterable[str], seconds: float) -> Iterator[tuple[str, str]]:
    """What these DNS servers call each address, as (address, name) while the answers come in.

    Most home routers know the name a device gave when it asked for its address,
    and keep it while that device is asleep.
    """
    names = {ipaddress.IPv4Address(ip).reverse_pointer + ".": ip for ip in ips}
    left = dict.fromkeys((server, name) for name in names for server in servers)
    end = time.monotonic() + seconds

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        while left and (time_left := end - time.monotonic()) > 0:
            batch = list(left)[:AT_ONCE]

            def ask(batch=batch) -> None:
                for server, name in batch:
                    left[server, name] = left.pop((server, name))  # to the back, in case it gets lost
                    send(s, question(name, recurse=True), (server, DNS_PORT))

            for data, server in replies([s], min(0.3, time_left), ask):
                try:
                    asked = read_name(data, 12)[0].lower()
                except (IndexError, ValueError):
                    continue
                if (server, asked) not in left:
                    continue
                del left[server, asked]
                for name, kind, value in records(data):
                    if (name, kind) == (asked, PTR):
                        yield names[name], str(value).split(".")[0]
                if not any(q in left for q in batch):
                    break
