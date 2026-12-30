#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""What is on this network, and which of it do the specs recognise?

The scanning half of ``router_setup.py``. It joins several views, because each
one misses what another sees:

* the DHCP server's lease list has every device's MAC, address and the name it
  asked under, including devices that are asleep. A docked Roomba can answer
  nothing at all, but its lease is still there. Reading it takes a login;
* the router's DNS often gives out the same names to anyone who asks;
* this computer's ARP table has the MAC of every device that is awake;
* live probes say what a device IS: mDNS, SSDP, and the discovery datagram each
  spec records in ``discovery.methods``.

Everything a device is matched on comes from its spec (``device.identification``
and ``device.discovery``), so a new spec is recognised without touching this
file. Nothing here contacts a vendor. What it sends is the discovery requests a
device's own app would send, name lookups, and an empty datagram to each address
on this network, which is how the ARP table gets filled.
"""

from __future__ import annotations

import fnmatch
import http.client
import ipaddress
import json
import os
import random
import re
import shutil
import socket
import subprocess
import time
from bisect import bisect_left
from collections.abc import Iterable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field, replace
from pathlib import Path
from urllib.parse import urlsplit

import _lan_dns as dns

REPO_ROOT = Path(__file__).resolve().parent.parent
REGISTRIES = REPO_ROOT / "registries"
SSDP = ("239.255.255.250", 1900)
HOME_ASSISTANT = "_home-assistant._tcp.local."


# --------------------------------------------------------------------------- model


@dataclass(frozen=True)
class Match:
    """One reason to think a device is a given spec's product."""

    spec: str
    how: str
    rank: int  # higher is better evidence; see SURE

    @property
    def sure(self) -> bool:
        return self.rank >= SURE


# Your account with a vendor knows best. A name the device gave itself, or a reply
# to a question only it answers, is evidence too. A MAC prefix is a hint: it names
# whoever made the radio.
BY_ACCOUNT, BY_NAME, BY_PROBE, BY_SERVICE, BY_SHARED_SERVICE, SURE, HINT = 6, 5, 5, 4, 3, 3, 1


@dataclass
class Device:
    mac: str  # "" for one that doesn't answer, and is known only by the name the router gives it
    ip: str = ""
    hostname: str = ""
    vendor: str = ""
    matches: list[Match] = field(default_factory=list)
    protected: str = ""  # why this one must never be blocked
    title: str = ""  # its own name and model, where we can find them out

    @property
    def best(self) -> Match | None:
        return max(self.matches, key=lambda m: m.rank, default=None)

    @property
    def spec(self) -> str | None:
        """The spec this device is, as opposed to might be."""
        return self.best.spec if self.best and self.best.sure else None

    @property
    def private_mac(self) -> bool:
        """A made-up address, as phones use. A rule keyed on it may not last."""
        return bool(self.mac) and bool(int(self.mac[:2], 16) & 2)


@dataclass(frozen=True)
class Answer:
    """A live reply: the device at *ip* is, or may be, *spec*'s product."""

    ip: str
    spec: str
    how: str
    rank: int
    said: dict = field(default_factory=dict, compare=False)  # its reply, if that is a JSON object

    @property
    def name(self) -> str:
        """The host name it gives for itself. A Roomba's has its id in it."""
        name = self.said.get("hostname")
        return name if isinstance(name, str) else ""


# ------------------------------------------------------------------ names and MACs


def clean(text: str, limit: int = 40) -> str:
    """A name from the network, safe to print and to write into a config.

    A DHCP host name is whatever the device says it is, so a hostile one could
    carry terminal escapes, or a quote that ends a router command early.
    """
    return re.sub(r"[^A-Za-z0-9 ._-]+", "", text)[:limit].strip()


def norm_mac(text: str) -> str | None:
    """``80-A5-89-0-0-1`` and friends as ``80:a5:89:00:00:01``; None if not a MAC."""
    parts = re.split(r"[:-]", text.strip())
    if len(parts) != 6 or not all(re.fullmatch(r"[0-9A-Fa-f]{1,2}", p) for p in parts):
        return None
    return ":".join(p.zfill(2).lower() for p in parts)


def _unicast(mac: str | None) -> bool:
    return bool(mac) and mac != "00:00:00:00:00:00" and not int(mac[:2], 16) & 1


def load_vendors(directory: Path = REGISTRIES) -> list[list[str]]:
    """The three IEEE tables, longest prefix first, as sorted lines."""
    names = ("ieee-oui36.tsv", "ieee-oui28.tsv", "ieee-oui.tsv")
    return [(directory / n).read_text(encoding="utf-8").splitlines() for n in names]


def vendor(mac: str, tables: list[list[str]]) -> str:
    """Who bought this address block, or "". Says who made the radio, not the product."""
    digits = mac.replace(":", "").upper()
    for size, rows in zip((9, 7, 6), tables, strict=True):
        i = bisect_left(rows, digits[:size])
        if i < len(rows) and rows[i].split("\t")[0] == digits[:size]:
            return rows[i].split("\t", 1)[1]
    return ""


# ------------------------------------------------------------------- lease lists


def parse_dnsmasq_leases(text: str) -> list[Device]:
    """``<expiry> <mac> <ip> <name or *> <client id>``: OpenWrt, Pi-hole, dnsmasq."""
    out = []
    for line in text.splitlines():
        cols = line.split()
        if len(cols) >= 4 and cols[0].isdigit() and _unicast(mac := norm_mac(cols[1])):
            out.append(Device(mac, cols[2], "" if cols[3] == "*" else cols[3]))
    return out


def parse_routeros_leases(text: str) -> list[Device]:
    """``/ip dhcp-server lease print terse``, as copied out of a terminal.

    The lease used last comes first, because a device that moved to another
    network keeps its old one for a while.
    """
    out = []
    rows = [dict(re.findall(r"([a-z-]+)=(.*?)(?= [a-z-]+=|$)", line.strip())) for line in text.splitlines()]
    for row in sorted(rows, key=lambda row: _seconds(row.get("last-seen", ""))):
        if _unicast(mac := norm_mac(row.get("mac-address", ""))):
            ip = row.get("active-address") or row.get("address", "")
            out.append(Device(mac, ip, row.get("host-name", "").strip('"')))
    return out


def _seconds(text: str) -> float:
    """RouterOS's ``1d2h3m4s``. "never", or nothing at all, is longest ago."""
    parts = re.findall(r"(\d+)([wdhms])", text)
    unit = {"w": 604800, "d": 86400, "h": 3600, "m": 60, "s": 1}
    return sum(int(n) * unit[u] for n, u in parts) if parts else float("inf")


def parse_leases(text: str) -> list[Device]:
    """Either lease format, told apart by what only RouterOS prints."""
    return parse_routeros_leases(text) if "mac-address=" in text else parse_dnsmasq_leases(text)


def parse_neighbours(text: str) -> list[Device]:
    """``ip neigh`` or ``arp -a`` on Linux, macOS or Windows."""
    out = []
    for line in text.splitlines():
        ip = re.search(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", line)
        mac = re.search(r"\b[0-9A-Fa-f]{1,2}(?:[:-][0-9A-Fa-f]{1,2}){5}\b", line)
        if ip and mac and _unicast(m := norm_mac(mac.group())):
            out.append(Device(m, ip.group()))
    return out


def _ask_system(*linux: str, other: tuple[str, ...]) -> str:
    """The output of a Linux ``ip`` command, or of its counterpart where there is none."""
    cmd = ["ip", "-4", *linux] if shutil.which("ip") else other
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=10, check=False).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def neighbours() -> list[Device]:
    """The devices this computer has talked to lately, from its own ARP table."""
    return parse_neighbours(_ask_system("neigh", other=("arp", "-a")))


def parse_gateways(text: str) -> list[str]:
    """The default routes' routers, from ``ip route`` or ``netstat -rn``, preferred one first."""
    return re.findall(r"^\s*(?:default(?: via)?|0\.0\.0\.0\s+0\.0\.0\.0)\s+(\d+(?:\.\d+){3})\b", text, re.M)


@dataclass(frozen=True)
class Network:
    """A network this computer is on: its own address there, the range, and the router."""

    me: str
    net: ipaddress.IPv4Network
    router: str = ""

    def __contains__(self, ip: str) -> bool:
        return ipaddress.IPv4Address(ip) in self.net

    def everyone(self) -> list[str]:
        """The addresses to look up. Of a very large network, only those around us and the router."""
        near = {ipaddress.ip_network(f"{ip}/24", strict=False) for ip in (self.me, self.router or self.me)}
        parts = near if self.net.num_addresses > 512 else {self.net}
        return [str(ip) for part in sorted(parts) for ip in part.hosts() if str(ip) != self.me]


def parse_networks(text: str) -> list[Network]:
    """The networks this computer is on, from ``ip addr``, ``ifconfig`` or Windows' ``ipconfig``.

    Leaves out VPNs, which the system calls a link to one other point.
    """
    pair = r"\b((?:\d+\.){3}\d+)(?:/| +netmask +|[^\n\d]*\n[^\n:]*: )(255(?:\.\d+){3}|0x[0-9a-f]{8}|\d+)\b"
    out = []
    for interface in re.split(r"\n(?=\S)", text):
        if "POINTOPOINT" in interface or "LOOPBACK" in interface:
            continue
        for ip, mask in re.findall(pair, interface):
            if mask.startswith("0x"):
                mask = str(ipaddress.IPv4Address(int(mask, 16)))
            out.append(Network(ip, ipaddress.ip_network(f"{ip}/{mask}", strict=False)))
    return out


def home_network(routers: Iterable[str] = ()) -> Network | None:
    """The network to scan: the one that has a router of ours on it.

    Not the one that leads to the internet, because with a VPN on, that is the VPN.
    """
    mine = parse_networks(_ask_system("addr", other=("ipconfig",) if os.name == "nt" else ("ifconfig",)))
    for router in [*routers, *parse_gateways(_ask_system("route", other=("netstat", "-rn")))]:
        for net in mine:
            if router in net:
                return replace(net, router=router)
    return mine[0] if mine else None


def resolvers(here: Network) -> list[str]:
    """The DNS servers this computer uses that are on this network, such as a Pi-hole."""
    found: list[str] = []
    for path in ("/run/systemd/resolve/resolv.conf", "/etc/resolv.conf"):
        try:
            found += re.findall(r"^nameserver\s+(\d+(?:\.\d+){3})\s*$", Path(path).read_text(), re.M)
        except OSError:
            pass
    return [ip for ip in found if ip in here]


def knock(ips: Iterable[str]) -> None:
    """Look each address up, which puts whoever is there in this computer's ARP table.

    An empty datagram to the discard port makes the system do the lookup.
    """
    for ip in ips:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:  # one each, or they fill its buffer
            dns.send(s, b"", (ip, 9))
        time.sleep(0.002)  # an access point drops broadcasts that come too fast


# ------------------------------------------------------------- what the specs ask


def _device(spec: dict) -> dict:
    return spec.get("device") or {}


def _ident(spec: dict) -> dict:
    return _device(spec).get("identification") or {}


def shared_types(directory: Path = REGISTRIES) -> set[str]:
    """Service types that name a platform (HomeKit, "has a web server"), not a product."""
    rows = (directory / "shared-service-types.tsv").read_text(encoding="utf-8").splitlines()
    return {row.split("\t")[0] for row in rows[1:]}


def holds(rule: dict, value: str | None) -> bool:
    """One ``match``/``value`` condition, as the schema defines the matchers."""
    kind = rule.get("match", "exact")
    if kind in ("present", "absent"):
        return (value is not None) == (kind == "present")
    if value is None:
        return False
    want = rule.get("value", "")
    if not rule.get("case_sensitive", True):
        value, want = value.lower(), want.lower()
    return {
        "exact": lambda: value == want,
        "prefix": lambda: value.startswith(want),
        "contains": lambda: want in value,
        "regex": lambda: re.search(want, value) is not None,
    }[kind]()


def by_name(hostname: str, specs: dict[str, dict]) -> list[Match]:
    """Specs whose ``dhcp_hostnames`` cover the name a device goes by."""
    name = hostname.lower()
    return [
        Match(stem, "its name", BY_NAME)
        for stem, spec in specs.items()
        if name and any(fnmatch.fnmatchcase(name, p) for p in _ident(spec).get("dhcp_hostnames", []))
    ]


def by_mac(mac: str, specs: dict[str, dict]) -> list[Match]:
    out = []
    for stem, spec in specs.items():
        for entry in _ident(spec).get("mac_prefixes", []):
            entry = {"prefix": entry} if isinstance(entry, str) else entry
            if mac.startswith(entry["prefix"].lower().replace("-", ":")):
                rank = SURE if entry.get("confidence") == "high" else HINT
                out.append(Match(stem, "its MAC prefix", rank))
                break
    return out


# ------------------------------------------------------------------- live probes


def mdns_answers(
    specs: dict[str, dict], seconds: float, here: Network, direct: set[str], names: dict[str, str]
) -> list[Answer]:
    """What the mDNS announcements say about each device. Fills in *names* by address."""
    claims: dict[str, list[tuple[str, list[dict]]]] = {}
    for stem, spec in specs.items():
        if kind := _ident(spec).get("mdns_service_type"):
            claims.setdefault(kind.lower(), []).append((stem, _ident(spec).get("mdns_txt_match", [])))
    shared = shared_types()
    platforms = (t for t in shared if t.startswith("_"))  # for the names of what announces them
    out = []
    for rec in dns.browse([*claims, *platforms, HOME_ASSISTANT], seconds, here.me, direct):
        if name := rec.hostname.split(".")[0]:
            out += [Answer(rec.address, m.spec, m.how, m.rank) for m in by_name(name, specs)]
            if rec.address in here:
                names[rec.address] = name
        if rec.service_type == HOME_ASSISTANT:
            out.append(Answer(rec.address, HOME_ASSISTANT, "", BY_SERVICE))
        # The spec whose conditions all hold wins, and more conditions beat fewer.
        # A shared type with no condition names a platform, so it says nothing.
        fits = [
            (len(rules), stem)
            for stem, rules in claims.get(rec.service_type, [])
            if (rules or rec.service_type not in shared)
            and all(holds(r, rec.txt.get(r["key"].lower())) for r in rules)
        ]
        most = max((n for n, _ in fits), default=0)
        rank = BY_SHARED_SERVICE if rec.service_type in shared else BY_SERVICE
        out += [Answer(rec.address, s, "its mDNS announcement", rank) for n, s in fits if n == most]
    return out


def _shuffled(questions: Iterable) -> list:
    """A small device has room for a few questions at a time. In another order, it misses other ones."""
    out = list(questions)
    random.shuffle(out)
    return out


def _headers(data: bytes) -> dict[str, str]:
    lines = data.decode("utf-8", "replace").splitlines()[1:]
    pairs = (line.split(":", 1) for line in lines if ":" in line)
    return {k.strip().lower(): v.strip() for k, v in pairs}


def _description(location: str, ip: str) -> dict[str, str]:
    """The UPnP description's fields, read only from the device that replied."""
    try:
        url = urlsplit(location)
        if url.scheme != "http" or url.hostname != ip:
            return {}
        conn = http.client.HTTPConnection(ip, url.port or 80, timeout=2)
        conn.request("GET", url.path or "/")
        body = conn.getresponse().read(65536).decode("utf-8", "replace")
    except (OSError, http.client.HTTPException, ValueError):
        return {}
    return {k: v.strip() for k, v in reversed(re.findall(r"<([A-Za-z]+)>([^<]+)</\1>", body))}


def ssdp_answers(
    specs: dict[str, dict], seconds: float, here: Network, direct: set[str]
) -> list[Answer]:
    """Search for each spec's own targets; read the description where one is shared."""
    shared = shared_types()
    claims: dict[str, list[tuple[str, list[dict]]]] = {}
    for stem, spec in specs.items():
        rules = _ident(spec).get("ssdp_match", [])
        for target in _ident(spec).get("ssdp_search_targets", []):
            if rules or target not in shared:
                claims.setdefault(target, []).append((stem, rules))
    out, seen = [], set()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(here.me))
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)

        def ask() -> None:
            for target in _shuffled(claims):
                for ip in (SSDP[0], *sorted(direct)):
                    search = (
                        f"M-SEARCH * HTTP/1.1\r\nHOST: {ip}:{SSDP[1]}\r\n"
                        f'MAN: "ssdp:discover"\r\nMX: 1\r\nST: {target}\r\n\r\n'
                    )
                    dns.send(s, search.encode(), (ip, SSDP[1]))
                time.sleep(0.01)

        heard = list(dns.replies([s], seconds, ask))
    for data, ip in heard:
        head = _headers(data)
        target = head.get("st", "")
        if target not in claims or (ip, target) in seen:
            continue
        seen.add((ip, target))
        about = None
        for stem, rules in claims[target]:
            if rules and about is None:
                about = _description(head.get("location", ""), ip)
            if all(holds(r, about.get(r["field"])) for r in rules):
                rank = BY_SHARED_SERVICE if target in shared else BY_SERVICE
                out.append(Answer(ip, stem, "its SSDP reply", rank))
    return out


def _kasa_plain(data: bytes) -> bytes:
    """TP-Link's autokey XOR, starting from 171 (the ``json_xor`` reply format)."""
    out, key = bytearray(), 171
    for byte in data:
        out.append(byte ^ key)
        key = byte
    return bytes(out)


def _dig(obj: object, path: str) -> object:
    """``system.model`` or ``[0].model`` in a JSON reply, or None if it isn't there."""
    for part in re.findall(r"[^.\[\]]+", path):
        if isinstance(obj, list):
            obj = {str(i): item for i, item in enumerate(obj)}
        obj = obj.get(part) if isinstance(obj, dict) else None
    return obj


def _cells(method: dict, data: bytes) -> dict[str, str]:
    """A ``delimited`` reply's fields by number. None at all if it isn't enclosed as it should be."""
    text = data.decode("utf-8", "replace").strip()
    if pair := method.get("enclosure"):
        if not (text.startswith(pair[0]) and text.endswith(pair[1])):
            return {}
        text = text[1:-1]
    return {str(i): cell for i, cell in enumerate(text.split(method["delimiter"]))}


def reply_fits(method: dict, data: bytes) -> bool | None:
    """Whether a datagram is this spec's kind of reply. None means it can't tell.

    Ports are shared: UDP 5678 carries both a Roomba's JSON and MikroTik's MNDP.
    """
    kind = method.get("response_format")
    rules = method.get("response_match", [])
    if kind in ("json", "json_xor"):
        try:
            obj = json.loads(_kasa_plain(data) if kind == "json_xor" else data)
        except (ValueError, RecursionError):
            return False
        keys = (method.get("identity_mapping") or {}).get("stable_keys") or []
        paths = [k["source"][5:] for k in keys if k["source"].startswith("json:")]
        if paths and all(_dig(obj, p) is None for p in paths):
            return False
        found = {r["source"]: _dig(obj, r["source"][5:]) for r in rules}
        return all(holds(r, None if (v := found[r["source"]]) is None else str(v)) for r in rules)
    if kind == "http":
        head = _headers(data)
        return bool(head) and all(holds(r, head.get(r["source"][7:].lower())) for r in rules)
    if kind == "delimited" and rules:
        cells = _cells(method, data)
        return all(holds(r, cells.get(r["source"].split(":")[1])) for r in rules)
    return None


def _said(data: bytes) -> dict:
    """What a reply says, if it is a JSON object."""
    try:
        said = json.loads(data)
    except (ValueError, RecursionError):
        return {}
    return said if isinstance(said, dict) else {}


def udp_probes(specs: dict[str, dict]) -> dict[int, list[tuple[str, dict]]]:
    """Every UDP discovery method that can be asked or overheard, by local port."""
    out: dict[int, list[tuple[str, dict]]] = {}
    for stem, spec in specs.items():
        for m in (_device(spec).get("discovery") or {}).get("methods") or []:
            udp = m.get("udp_broadcast") or {}
            if any(udp.get(key) for key in ("probe_hex", "probe_template", "passive_ok")):
                out.setdefault(udp.get("listen_port", udp["port"]), []).append((stem, udp))
    return out


def _question(udp: dict, me: str, port: int) -> bytes:
    """The probe to send, if there is one. A template tells the device where to answer."""
    text = udp.get("probe_template", "").replace("{local_ip}", me)
    return bytes.fromhex(udp.get("probe_hex", "")) or text.replace("{listen_port}", str(port)).encode()


def udp_answers(
    port: int, asks: list[tuple[str, dict]], seconds: float, here: Network, direct: set[str]
) -> list[Answer]:
    """Send the probes that share a port, and sort the replies between their specs."""
    out = []
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(here.me))
        try:
            s.bind(("", port))
        except OSError:
            s.bind(("", 0))  # taken or privileged: replies to the sender still arrive
        mine = s.getsockname()[1]
        # Both kinds of broadcast: with a VPN on, only the network's own address goes to the network.
        everybody = ("255.255.255.255", str(here.net.broadcast_address))
        questions = {
            (question, udp["port"]): (udp["multicast_group"],) if udp.get("multicast_group") else everybody
            for _stem, udp in asks
            if (question := _question(udp, here.me, mine))
        }

        def ask() -> None:
            for question, to in _shuffled(questions):
                for ip in (*questions[question, to], *sorted(direct)):
                    dns.send(s, question, (ip, to))
                time.sleep(0.01)

        ours = {question for question, _to in questions}
        for data, ip in dns.replies([s], seconds, ask):
            if data in ours:
                continue  # a broadcast comes back to whoever sent it
            fits = [(stem, reply_fits(udp, data)) for stem, udp in asks]
            sure = [stem for stem, ok in fits if ok]
            maybe = [] if sure else [stem for stem, ok in fits if ok is None]
            out += [Answer(ip, stem, "its reply to a probe", BY_PROBE, _said(data)) for stem in sure]
            out += [Answer(ip, stem, "a reply on its port", HINT) for stem in maybe]
    return out


def probe(
    specs: dict[str, dict], seconds: float, here: Network, known: Iterable[str] = (), say=print
) -> tuple[list[Answer], dict[str, str]]:
    """Ask everybody all that the specs know how to ask. Returns the answers, and names by address.

    Everything is asked of everybody at once and, again and again, of each device
    by itself: those in *known* from the start, and the others once they turn up.
    A probe that can't run is reported, not fatal.
    """
    direct = set(known)
    own_names: dict[str, str] = {}
    names: dict[str, str] = {}

    def ask_router() -> list[Answer]:
        servers = {here.router, *resolvers(here)} - {""}
        for ip, name in dns.reverse(servers, here.everyone(), seconds):
            names.setdefault(ip, name)
            direct.add(ip)  # it may be asleep, and a question or two may wake it
        return []

    jobs = {
        "SSDP": lambda: ssdp_answers(specs, seconds, here, direct),
        "mDNS": lambda: mdns_answers(specs, seconds, here, direct, own_names),
        "Router DNS": ask_router,
    }
    for port, asks in udp_probes(specs).items():
        jobs[f"UDP {port}"] = lambda p=port, a=asks: udp_answers(p, a, seconds, here, direct)
    out: list[Answer] = []
    end = time.monotonic() + seconds
    with ThreadPoolExecutor(len(jobs)) as pool:
        running = {name: pool.submit(job) for name, job in jobs.items()}
        while (left := end - time.monotonic()) > 0:
            knock(ip for ip in here.everyone() if ip not in direct)
            time.sleep(min(left, dns.AGAIN / 2))
            direct.update(d.ip for d in neighbours() if d.ip in here)
        for name, job in running.items():
            try:
                out += job.result()
            except OSError as exc:
                say(f"{name} probe failed: {exc}")
    if late := {a.ip for a in out} - direct:
        knock(late)
        time.sleep(0.3)
    return out, own_names | names


# --------------------------------------------------------------------- inventory


def inventory(
    leases: list[Device],
    seen: list[Device],
    answers: list[Answer],
    specs: dict[str, dict],
    protect: dict[str, str] | None = None,
    names: dict[str, str] | None = None,
) -> list[Device]:
    """One row per MAC, best evidence attached. *protect* maps address to reason.

    A device that only the router's DNS knows about gets a row without a MAC, if
    its name says what it is.
    """
    names = {a.ip: a.name for a in answers if a.name} | (names or {})
    found: dict[str, Device] = {}
    for dev in [*leases, *seen]:
        have = found.setdefault(dev.mac, dev)
        have.ip = have.ip or dev.ip
        have.hostname = have.hostname or dev.hostname or names.get(have.ip, "")
    there = {dev.ip for dev in found.values()}
    asleep = [Device("", ip, name) for ip, name in names.items() if ip not in there and by_name(name, specs)]
    rows = [*found.values(), *asleep]
    tables = load_vendors()
    guard = dict(protect or {})
    guard |= {a.ip: "Home Assistant" for a in answers if a.spec == HOME_ASSISTANT}
    for dev in rows:
        dev.vendor = vendor(dev.mac, tables)
        dev.protected = guard.get(dev.ip, "")
        live = {Match(a.spec, a.how, a.rank) for a in answers if a.ip == dev.ip and a.spec in specs}
        dev.matches = sorted(
            [*by_name(dev.hostname, specs), *live, *by_mac(dev.mac, specs)],
            key=lambda m: (-m.rank, m.spec),
        )
    return sorted(rows, key=lambda d: (d.spec is None, _ip_key(d.ip), d.mac))


def _ip_key(ip: str) -> tuple[int, ...]:
    return tuple(int(p) for p in ip.split(".")) if re.fullmatch(r"[\d.]+", ip) else (999,)
