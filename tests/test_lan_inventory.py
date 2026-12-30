# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Tests for scripts/_lan_inventory.py: who is on the network, and what they are.

Two mistakes matter here. Missing a sleeping robot means it is never offered for
blocking; calling a laptop a robot means someone blocks their laptop. The probes
run against small fakes on loopback, so nothing leaves the machine.
"""

from __future__ import annotations

import ipaddress
import json
import socket
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest

import _lan_inventory as lan
from _lan_discovery import ServiceRecord

ROBOT, LAPTOP, TV = "80:a5:89:00:00:01", "80:a5:89:00:00:03", "02:00:00:00:00:02"
LOOPBACK = lan.Network("127.0.0.1", ipaddress.ip_network("127.0.0.0/8"))
HOME = lan.Network("192.168.1.20", ipaddress.ip_network("192.168.1.0/24"), "192.168.1.1")


def _spec(**identification) -> dict:
    return {"device": {"name": "Thing", "identification": identification}}


# ----------------------------------------------------------- reading the router


@pytest.mark.parametrize("text", [
    f"1766700000 {ROBOT} 192.168.1.50 Roomba-3192 01:{ROBOT}\nduid 00:01:00:01\n",
    '0 D  address=192.168.1.50 mac-address=80:A5:89:00:00:01 client-id=1:80:a5:89:0:0:1 '
    'server=defconf status=bound active-address=192.168.1.50 host-name="Roomba-3192"\n',
])  # fmt: skip
def test_both_lease_formats_give_the_same_device(text):
    (dev,) = lan.parse_leases(text)
    assert (dev.mac, dev.ip, dev.hostname) == (ROBOT, "192.168.1.50", "Roomba-3192")


@pytest.mark.parametrize("old, new", [("never", "3m"), ("29m58s", "4s"), ("1d2h", "9h30m"), ("1w", "6d23h")])
def test_a_device_that_moved_is_listed_where_it_is_now(specs, old, new):
    """MikroTik still lists its lease on the old network, as in use until it runs out."""
    text = (
        f"0   address=192.168.1.50 mac-address=80:A5:89:00:00:01 server=main status=bound last-seen={old} "
        "active-address=192.168.1.50 host-name=Roomba-3192000000000001\n"
        f"1 D address=192.168.1.51 mac-address=80:A5:89:00:00:01 server=iot status=bound last-seen={new} "
        "active-address=192.168.1.51 host-name=Roomba-3192000000000001\n"
    )
    (robot,) = lan.inventory(lan.parse_leases(text), [], [], specs)
    assert (robot.ip, robot.spec) == ("192.168.1.51", "irobot-roomba")


@pytest.mark.parametrize("line", [
    f"192.168.1.50 dev br0 lladdr {ROBOT} STALE",
    "? (192.168.1.50) at 80:a5:89:0:0:1 on en0 ifscope [ethernet]",
    "  192.168.1.50          80-a5-89-00-00-01     dynamic",
])  # fmt: skip
def test_the_arp_table_is_read_on_every_system(line):
    broadcast = "? (192.168.1.255) at ff:ff:ff:ff:ff:ff on en0\n192.168.1.9 dev br0 FAILED\n"
    assert [(d.mac, d.ip) for d in lan.parse_neighbours(broadcast + line)] == [(ROBOT, "192.168.1.50")]


# ------------------------------------------------------------ which network is home?


@pytest.mark.parametrize("text, want", [
    ("default via 192.168.1.1 dev wlan0 proto dhcp\n192.168.1.0/24 dev wlan0", ["192.168.1.1"]),
    ("default via 10.8.0.1 dev tun0\ndefault via 192.168.1.1 dev wlan0 metric 600", ["10.8.0.1", "192.168.1.1"]),
    ("Destination  Gateway  Flags\ndefault   link#22  UCSg  utun4\ndefault   192.168.1.1   UGScIg  en0", ["192.168.1.1"]),
    ("     0.0.0.0     0.0.0.0    192.168.1.1    192.168.1.20     25", ["192.168.1.1"]),
    ("192.168.1.0/24 dev eth0 scope link", []),
])  # fmt: skip
def test_the_gateways_are_found_on_every_system(text, want):
    assert lan.parse_gateways(text) == want


LINUX = """\
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    inet 127.0.0.1/8 scope host lo
       valid_lft forever preferred_lft forever
3: wlan: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc noqueue state UP group default qlen 1000
    inet 192.168.1.20/24 brd 192.168.1.255 scope global dynamic noprefixroute wlan
       valid_lft 85000sec preferred_lft 85000sec
5: tun0: <POINTOPOINT,MULTICAST,NOARP,UP,LOWER_UP> mtu 1500 qdisc fq_codel state UNKNOWN group default qlen 500
    inet 10.8.0.2/24 scope global noprefixroute tun0
       valid_lft forever preferred_lft forever
"""
MAC = """\
lo0: flags=8049<UP,LOOPBACK,RUNNING,MULTICAST> mtu 16384
\tinet 127.0.0.1 netmask 0xff000000
en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500
\tether 80:a5:89:00:00:03
\tinet6 fe80::1%en0 prefixlen 64 secured scopeid 0xb
\tinet 192.168.1.20 netmask 0xffffff00 broadcast 192.168.1.255
\tstatus: active
utun4: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1380
\tinet 10.8.0.2 --> 10.8.0.1 netmask 0xffffff00
"""
WINDOWS = """\

Windows-IP-Konfiguration


Drahtlos-LAN-Adapter WLAN:

   Verbindungsspezifisches DNS-Suffix: lan
   Verbindungslokale IPv6-Adresse  . : fe80::1%12
   IPv4-Adresse  . . . . . . . . . . : 192.168.1.20
   Subnetzmaske  . . . . . . . . . . : 255.255.255.0
   Standardgateway . . . . . . . . . : 192.168.1.1

Ethernet-Adapter vEthernet (WSL):

   IPv4-Adresse  . . . . . . . . . . : 172.20.0.1
   Subnetzmaske  . . . . . . . . . . : 255.255.240.0
   Standardgateway . . . . . . . . . :
"""


@pytest.mark.parametrize("text, more", [(LINUX, []), (MAC, []), (WINDOWS, ["172.20.0.0/20"])])
def test_the_networks_are_found_on_every_system_and_a_vpn_is_not_one(text, more):
    found = lan.parse_networks(text)
    assert [str(n.net) for n in found] == ["192.168.1.0/24", *more]
    assert found[0].me == "192.168.1.20"


@pytest.mark.parametrize("routers, routes, want", [
    # With a VPN on, everything for the internet goes there. That made a scan come back empty.
    ([], "default via 10.8.0.1 dev tun0\ndefault via 192.168.1.1 dev eth0 metric 600", ("192.168.1.0/24", "192.168.1.1")),
    ([], "default via 172.16.0.1 dev eth1\ndefault via 192.168.1.1 dev eth0", ("172.16.0.0/16", "172.16.0.1")),
    (["192.168.1.1"], "default via 172.16.0.1 dev eth1", ("192.168.1.0/24", "192.168.1.1")),
    (["203.0.113.7"], "default via 10.8.0.1 dev tun0", ("192.168.1.0/24", "")),
])  # fmt: skip
def test_the_network_scanned_is_the_one_with_the_router_on_it(monkeypatch, routers, routes, want):
    addresses = "2: eth0: <BROADCAST>\n inet 192.168.1.20/24 brd\n3: eth1: <BROADCAST>\n inet 172.16.0.9/16 brd\n"
    monkeypatch.setattr(lan, "_ask_system", lambda what, other: {"addr": addresses, "route": routes}[what])
    here = lan.home_network(routers)
    assert (str(here.net), here.router) == want


def test_a_large_network_is_only_searched_around_us_and_the_router():
    home = lan.Network("10.0.7.20", ipaddress.ip_network("10.0.0.0/8"), "10.0.0.1")
    assert {ip.rsplit(".", 1)[0] for ip in home.everyone()} == {"10.0.0", "10.0.7"}
    assert "10.0.7.20" not in home.everyone()
    assert len(HOME.everyone()) == 253
    assert "10.200.0.1" in home  # it still counts if it turns up by itself


def test_only_dns_servers_on_this_network_are_asked_for_names(monkeypatch, tmp_path):
    """A company's DNS server, reached over a VPN, has no business with the devices at home."""
    conf = tmp_path / "resolv.conf"
    conf.write_text("nameserver 10.8.0.1\nnameserver 192.168.1.9\nnameserver 127.0.0.53\nnameserver fe80::1\n")
    monkeypatch.setattr(lan, "Path", lambda _path: conf)
    assert set(lan.resolvers(HOME)) == {"192.168.1.9"}


def test_a_hostile_name_cannot_carry_escapes_or_quotes():
    assert lan.clean('\x1b[2JTV"; /system reset #') == "2JTV system reset"


# ---------------------------------------------------------- which spec is this?


@pytest.mark.parametrize("name, stem", [
    ("Roomba-3192000000000001", "irobot-roomba"),
    ("iRobot-3192000000000001", "irobot-roomba"),
    ("roborock-vacuum-a15", "roborock-local"),
    ("my-roomba-dashboard", None),
    ("", None),
])  # fmt: skip
def test_a_sleeping_device_is_recognised_by_its_lease_alone(specs, name, stem):
    """A docked Roomba answers no probe. The name in the lease list is all there is."""
    (dev,) = lan.inventory([lan.Device(LAPTOP, "192.168.1.50", name)], [], [], specs)
    assert dev.spec == stem


def test_a_sleeping_device_the_router_can_only_name_is_listed_too(specs):
    names = {"192.168.1.50": "Roomba-3192", "192.168.1.51": "nas", "192.168.1.52": "iRobot-3192"}
    awake = lan.Device(ROBOT, "192.168.1.52")
    found = lan.inventory([], [awake], [], specs, names=names)
    assert [(d.mac, d.ip, d.hostname, d.spec) for d in found] == [
        ("", "192.168.1.50", "Roomba-3192", "irobot-roomba"),
        (ROBOT, "192.168.1.52", "iRobot-3192", "irobot-roomba"),
    ]


def test_a_shared_radio_chip_is_a_hint_and_never_a_verdict(specs):
    """AzureWave's chips are in robots and in laptops, so the prefix must not decide."""
    (dev,) = lan.inventory([lan.Device(LAPTOP, "192.168.1.20", "my-laptop")], [], [], specs)
    assert dev.spec is None
    assert "irobot-roomba" in {m.spec for m in dev.matches}
    assert dev.vendor.startswith("AzureWave")


def test_every_dhcp_name_points_at_one_spec(specs):
    owner: dict[str, str] = {}
    for stem, spec in specs.items():
        for name in lan._ident(spec).get("dhcp_hostnames", []):
            assert name not in owner, f"{name} is claimed by {owner[name]} and {stem}"
            owner[name] = stem
    assert owner["roomba-*"] == "irobot-roomba"


def test_the_two_views_are_joined_and_protected_devices_marked(specs):
    leases = [lan.Device(ROBOT, "192.168.1.50", "Roomba-1"), lan.Device(TV, "192.168.1.51", "tv")]
    seen = [lan.Device(TV, "192.168.1.51"), lan.Device(LAPTOP, "192.168.1.1")]
    answers = [
        lan.Answer("192.168.1.51", lan.HOME_ASSISTANT, "", lan.BY_SERVICE),
        lan.Answer("192.168.1.99", "lg-webos", "a reply from nobody we know", lan.BY_PROBE),
    ]
    found = lan.inventory(leases, seen, answers, specs, {"192.168.1.1": "the router"})
    assert [(d.ip, d.protected) for d in found] == [
        ("192.168.1.50", ""),  # recognised ones come first
        ("192.168.1.1", "the router"),
        ("192.168.1.51", "Home Assistant"),
    ]


# ------------------------------------------------------------------ live probes


def test_a_roomba_reply_is_told_from_mikrotiks_on_the_same_port(specs):
    asks = dict(lan.udp_probes(specs)[5678])
    robot = {"ver": "3", "hostname": "Roomba-3192000000000000", "robotname": "Robot", "ip": "192.168.1.50"}
    assert lan.reply_fits(asks["irobot-roomba"], json.dumps(robot).encode()) is True
    mndp = b"\x00\x00\x00\x01\x00\x01\x00\x06\xaa\xbb\xcc\xdd\xee\xff\x00\x05\x00\x04core"
    assert lan.reply_fits(asks["irobot-roomba"], mndp) is False


@pytest.mark.parametrize("port, reply, sure", [
    (48899, b"192.0.2.40,001122334455,AK001-ZJ2145", {"magic-home-zengge-wifi"}),
    (48899, b"192.0.2.41,34EAE7AABBCC,HF-LPB130", {"limitlessled-milight-bridge"}),
    (48899, b"192.0.2.42,34EAE7AABBCC,", set()),  # an old Mi-Light bridge, or some other maker's module
    (31415, b"(Bedroom;DEVICE;ID;20:F8:5E:AA:BB:CC;FAN,HAIKU,SERIES)", {"big-ass-fans-senseme"}),
    (31415, b"<ALL;DEVICE;ID;GET>", set()),  # the question, from someone else's phone
    (31415, b"", set()),
    (10008, b'[{"command":"iam","address":"192.0.2.43:4321","model":"lumi.gateway"}]', {"aqara-hub"}),
    (10008, b"[]", set()),
])  # fmt: skip
def test_a_reply_is_read_the_way_its_spec_describes_it(specs, port, reply, sure):
    assert {stem for stem, udp in lan.udp_probes(specs)[port] if lan.reply_fits(udp, reply)} == sure


def test_a_probe_can_say_where_to_answer():
    """An Aqara hub replies to the address and port written inside the question."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as hub:
        hub.bind(("127.0.0.1", 0))

        def answer() -> None:
            asked = json.loads(hub.recvfrom(200)[0])
            hub.sendto(b'[{"command": "iam"}]', (asked["address"], int(asked["port"])))

        thread = threading.Thread(target=answer, daemon=True)
        thread.start()
        ask = {
            "port": hub.getsockname()[1],
            "multicast_group": lan.SSDP[0],  # on loopback only, unlike a broadcast
            "probe_template": '{"address":"{local_ip}","port":"{listen_port}"}',
            "response_format": "json",
            "response_match": [{"source": "json:[0].command", "match": "exact", "value": "iam"}],
        }
        got = lan.udp_answers(0, [("hub", ask)], 0.3, LOOPBACK, {"127.0.0.1"})
        thread.join(1)
    assert [(a.spec, a.rank) for a in got] == [("hub", lan.BY_PROBE)]


def test_a_udp_probe_is_sent_and_its_reply_sorted():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as device:
        device.bind(("127.0.0.1", 0))

        def answer() -> None:
            data, who = device.recvfrom(100)
            device.sendto(data, who)  # as a broadcast comes back to its sender
            device.sendto(b'{"model": "X1", "hostname": "X1-3192"}' if data == b"who" else b"{}", who)

        thread = threading.Thread(target=answer, daemon=True)
        thread.start()
        ask = {
            "port": device.getsockname()[1],
            "multicast_group": lan.SSDP[0],
            "probe_hex": b"who".hex(),
            "response_format": "json",
        }
        mine = ask | {"identity_mapping": {"stable_keys": [{"source": "json:model"}]}}
        other = ask | {"identity_mapping": {"stable_keys": [{"source": "json:serial"}]}}
        unsure = {k: v for k, v in ask.items() if k != "response_format"}
        got = lan.udp_answers(0, [("mine", mine), ("other", other), ("unsure", unsure)], 0.3, LOOPBACK, {"127.0.0.1"})
        thread.join(1)
    assert [(a.spec, a.ip, a.name) for a in got] == [("mine", "127.0.0.1", "X1-3192")]


@pytest.mark.parametrize("reply", [b"[1]", b"\x00\x01", b"{}", b'{"hostname": 5}', b"5"])
def test_a_reply_without_a_name_has_none(reply):
    assert lan.Answer("192.168.1.50", "a", "a test", lan.BY_PROBE, lan._said(reply)).name == ""


class _Descriptor(BaseHTTPRequestHandler):
    def do_GET(self) -> None:  # noqa: N802 - the name http.server calls
        body = b"<root><device><manufacturer>Hisense</manufacturer></device></root>"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_args) -> None:
        pass


def test_a_shared_ssdp_type_needs_the_description_to_agree(monkeypatch):
    shared = "urn:schemas-upnp-org:device:MediaRenderer:1"
    assert shared in lan.shared_types()
    rule = {"field": "manufacturer", "match": "exact"}
    specs = {
        "right": _spec(ssdp_search_targets=[shared], ssdp_match=[rule | {"value": "Hisense"}]),
        "wrong": _spec(ssdp_search_targets=[shared], ssdp_match=[rule | {"value": "Sony"}]),
        "bare": _spec(ssdp_search_targets=[shared]),
        "own": _spec(ssdp_search_targets=["urn:example:own:1"]),
    }
    web = HTTPServer(("127.0.0.1", 0), _Descriptor)
    threading.Thread(target=web.serve_forever, daemon=True).start()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as tv:
        tv.bind(("127.0.0.1", 0))

        def answer() -> None:
            for _ in range(2):
                data, who = tv.recvfrom(1000)
                target = lan._headers(data)["st"]
                where = f"http://127.0.0.1:{web.server_port}/d.xml"
                tv.sendto(f"HTTP/1.1 200 OK\r\nLOCATION: {where}\r\nST: {target}\r\n\r\n".encode(), who)

        threading.Thread(target=answer, daemon=True).start()
        monkeypatch.setattr(lan, "SSDP", (lan.SSDP[0], tv.getsockname()[1]))
        got = lan.ssdp_answers(specs, 0.5, LOOPBACK, {"127.0.0.1"})
    web.shutdown()
    web.server_close()
    assert {(a.spec, a.rank) for a in got} == {("right", lan.BY_SHARED_SERVICE), ("own", lan.BY_SERVICE)}


def test_a_description_is_only_fetched_from_the_device_that_replied():
    assert lan._description("http://192.0.2.7/d.xml", "192.168.1.50") == {}
    assert lan._description("file:///etc/passwd", "192.168.1.50") == {}
    assert lan._description("http://[192.168.1.50/d.xml", "192.168.1.50") == {}


def test_mdns_wants_proof_for_a_shared_type(monkeypatch):
    hap, own, alexa = "_hap._tcp.local.", "_own._tcp.local.", "_amzn-alexa._tcp.local."
    assert {hap, alexa} <= lan.shared_types()
    specs = {
        "bare": _spec(mdns_service_type=hap),
        "exact": _spec(mdns_service_type=hap, mdns_txt_match=[{"key": "md", "value": "Lamp"}]),
        "own": _spec(mdns_service_type=own),
        "own-pro": _spec(mdns_service_type=own, mdns_txt_match=[{"key": "Tier", "match": "present"}]),
        "robot": _spec(dhcp_hostnames=["roomba-*"]),
    }

    def heard(types, *_args):
        assert {hap, own, alexa, lan.HOME_ASSISTANT} <= set(types)
        rec = ServiceRecord
        return [
            rec(service_type=hap, address="1", txt={"md": "Lamp"}),
            rec(service_type=hap, address="2", txt={"md": "Someone else's"}),
            rec(service_type=own, address="3"),
            rec(service_type=own, address="4", txt={"tier": "pro"}),
            rec(service_type=lan.HOME_ASSISTANT, address="5"),
            rec(service_type=alexa, address="192.168.1.50", hostname="Roomba-3192.local."),
            rec(service_type=alexa, address="203.0.113.7", hostname="Echo.local."),
        ]

    names: dict[str, str] = {}
    monkeypatch.setattr(lan.dns, "browse", heard)
    got = {(a.ip, a.spec) for a in lan.mdns_answers(specs, 0, HOME, set(), names)}
    assert got == {
        ("1", "exact"),
        ("3", "own"),
        ("4", "own-pro"),
        ("5", lan.HOME_ASSISTANT),
        ("192.168.1.50", "robot"),
    }
    assert names == {"192.168.1.50": "Roomba-3192"}


def _probe(monkeypatch, seconds: float, **fakes):
    """Run every probe at once with these stand-ins, so that nothing leaves the machine."""
    quiet = {"ssdp_answers": lambda *_a: [], "mdns_answers": lambda *_a: [], "neighbours": lambda: []}
    for name, fake in (quiet | {"knock": lambda _ips: None} | fakes).items():
        monkeypatch.setattr(lan.dns if name == "reverse" else lan, name, fake)
    said: list[str] = []
    return *lan.probe({}, seconds, HOME, ["192.168.1.50"], said.append), said


def test_one_failing_probe_does_not_stop_the_others(monkeypatch):
    def broken(*_args):
        raise OSError("no such network")

    answers, _, said = _probe(
        monkeypatch, 0, ssdp_answers=broken, reverse=lambda *_a: [],
        mdns_answers=lambda *_a: [lan.Answer("192.168.1.50", "x", "", 4)],
    )  # fmt: skip
    assert [a.spec for a in answers] == ["x"]
    assert said == ["SSDP probe failed: no such network"]


def test_whoever_turns_up_is_asked_by_itself(monkeypatch):
    """A firewall on this computer lets an answer in only from an address we asked."""
    asked: set[str] = set()

    def ssdp(_specs, seconds, _here, direct):
        end = lan.time.monotonic() + seconds
        while len(direct) < 3 and lan.time.monotonic() < end:
            lan.time.sleep(0.01)
        asked.update(direct)
        return []

    neighbours = [lan.Device(TV, "192.168.1.51"), lan.Device(LAPTOP, "10.8.0.1")]
    _, names, _ = _probe(
        monkeypatch, 1.2, ssdp_answers=ssdp, neighbours=lambda: neighbours,
        mdns_answers=lambda _specs, _seconds, _here, _direct, names: names.update({"192.168.1.51": "tv-2"}) or [],
        reverse=lambda *_a: iter([("192.168.1.52", "Roomba-3192"), ("192.168.1.51", "tv")]),
    )  # fmt: skip
    assert asked == {"192.168.1.50", "192.168.1.51", "192.168.1.52"}
    assert names == {"192.168.1.52": "Roomba-3192", "192.168.1.51": "tv"}
