# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Tests for scripts/router_setup.py: what ends up on somebody's router.

They read the generated scripts, because no router is available here. The scripts
themselves were run against OpenWrt and RouterOS in virtual machines, with
pretend devices behind them (docs/router-setup.md says which versions). Several
tests below hold on to something that only showed up there.
"""

from __future__ import annotations

import functools
import ipaddress
import itertools
import re
import shutil
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import pytest

import _lan_inventory as lan
import router_setup as rs

ROBOT = rs.Choice("80:a5:89:00:00:01", "192.168.1.50", "Roomba", "irobot-roomba", ("internet",))
LG = rs.Choice("50:14:79:00:00:02", "192.168.1.51", "LG TV", "lg-webos", ("updates", "ads"))
ROKU = rs.Choice("aa:bb:cc:00:00:03", "192.168.1.52", "Roku", "roku-ecp", ("ads",))
LAMP = rs.Choice("aa:bb:cc:00:00:04", "192.168.1.53", "Lamp", None, (), ("192.168.1.9",))
PLUG = rs.Choice("aa:bb:cc:00:00:05", "192.168.1.54", "Plug")
ALL = [ROBOT, LG, ROKU, LAMP, PLUG]
HOME = lan.Network("192.168.1.20", ipaddress.ip_network("192.168.1.0/24"), "192.168.1.1")


@pytest.fixture(autouse=True)
def _own_folder(tmp_path, monkeypatch):
    """So that no test reads or overwrites what you saved yourself."""
    monkeypatch.setattr(rs, "OUT", tmp_path / rs.OUT.name)


def _plan(specs, devices, router="openwrt") -> rs.Plan:
    return rs.make_plan(rs.Setup(router, "root@192.168.1.1", devices=list(devices)), specs)


def _tool(folder: Path, name: str, body: str) -> None:
    path = folder / name
    path.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
    path.chmod(0o755)


# --------------------------------------------------------------------- the plan


def test_each_choice_goes_to_the_right_mechanism(specs):
    plan = _plan(specs, ALL)
    assert plan.offline == [ROBOT]
    assert plan.router_dns == [LG]
    assert plan.other_dns == {rs.AD_DNS: [ROKU], ("192.168.1.9",): [LAMP]}


def test_updates_and_ads_are_blocked_by_name_but_never_the_clock(specs):
    names = {r.host for r in _plan(specs, [LG]).names}
    assert {"snu.lge.com", "lgsmartad.com"} <= names
    assert not {h for h in names if h in ("lgtvsdp.com", "nextlgsdp.com")}


def test_names_are_only_blocked_for_the_devices_that_asked(specs):
    assert _plan(specs, [ROBOT, ROKU, LAMP, PLUG]).names == []


def test_a_spec_with_no_known_servers_says_so(specs):
    roku = rs.replace(ROKU, block=("updates",))
    assert "Roku: no update servers are known, so none are blocked." in _plan(specs, [roku]).notes


def test_a_dns_server_you_chose_is_never_managed(specs):
    """Sending the Pi-hole's own lookups back to the Pi-hole is a loop."""
    pihole = rs.replace(ROBOT, ip="192.168.1.9", name="pihole")
    with pytest.raises(SystemExit, match="pihole"):
        _plan(specs, [LAMP, pihole])
    _plan(specs, [LAMP, rs.replace(pihole, block=())])  # fixing its address is a good idea


# ----------------------------------------------------------------- devices.yaml


def test_choices_survive_a_round_trip(tmp_path):
    before = rs.Setup("routeros", "admin@192.168.1.1", ("192.168.1.9",), ALL)
    rs.save(before, tmp_path / "x" / "devices.yaml")
    assert rs.load(tmp_path / "x" / "devices.yaml") == before


@pytest.mark.parametrize("line", [
    "mac: nonsense, ip: 192.168.1.5",
    "mac: 'aa:bb:cc:00:00:09', ip: 192.168.1.500",
    "mac: 'aa:bb:cc:00:00:09'",
    "mac: 'aa:bb:cc:00:00:09', ip: 192.168.1.5, block: [everything]",
    "mac: 'aa:bb:cc:00:00:09', ip: 192.168.1.5, block: [updates], dns: 192.168.1.9",
    "mac: 'aa:bb:cc:00:00:09', ip: 192.168.1.5, dns: \"9.9.9.9'; reboot; '\"",
])  # fmt: skip
def test_a_hand_edit_that_makes_no_sense_is_refused(tmp_path, line):
    path = tmp_path / "devices.yaml"
    path.write_text(f"router: openwrt\ndevices:\n- {{name: x, {line}}}\n", encoding="utf-8")
    with pytest.raises(SystemExit):
        rs.load(path)


@pytest.mark.parametrize("line", [
    "router: netgear",
    "router: openwrt\ndevices: [a lamp]",
    "router: openwrt\ndevices: {",
    "- a list",
    "router: openwrt\ndevices:\n"
    "- {mac: 'aa:bb:cc:00:00:01', ip: 192.168.1.5}\n- {mac: 'aa:bb:cc:00:00:02', ip: 192.168.1.5}",
])  # fmt: skip
def test_a_file_that_makes_no_sense_is_refused(tmp_path, line):
    path = tmp_path / "devices.yaml"
    path.write_text(line + "\n", encoding="utf-8")
    with pytest.raises(SystemExit):
        rs.load(path)


@pytest.mark.parametrize("router", rs.RENDER)
def test_a_hostile_device_name_cannot_reach_the_router(tmp_path, specs, router):
    """A device picks its own DHCP name, and that name goes into a root script."""
    path = tmp_path / "devices.yaml"
    evil = "x'\\\"; $(reboot) `reboot` ]} #\\n/system reset"
    row = f'{{name: "{evil}", mac: "aa:bb:cc:00:00:09", ip: 192.168.1.5, block: [internet]}}'
    path.write_text(f"router: {router}\ndevices:\n- {row}\n", encoding="utf-8")
    name = rs.load(path).devices[0].name
    assert re.fullmatch(r"[A-Za-z0-9 ._-]+", name)
    script = rs.RENDER[router](rs.make_plan(rs.load(path), specs))
    assert "reboot" in script  # the harmless letters stay
    assert "$(reboot)" not in script and "`reboot" not in script and "/system reset" not in script


@pytest.mark.parametrize("host", [
    "a.com' ; reboot ; '",
    "x name=y",
    "evil.com\n/system reset",
    "$(reboot).example.com",
    "-x.example.com",
    "192.168.1.1",
    "example",
])
def test_a_blocklist_name_that_is_not_a_dns_name_is_refused(specs, monkeypatch, host):
    """A host goes unquoted into RouterOS and inside single quotes in a root shell."""
    rule = rs.Rule(host, True, ("lg-webos",), ("update",), "reported")
    monkeypatch.setattr(rs, "select", lambda entries, profile: SimpleNamespace(block=[rule], vetoed=[]))
    with pytest.raises(SystemExit, match="not a plain DNS name"):
        _plan(specs, [LG])


def test_every_catalogue_blocklist_name_is_a_plain_dns_name(specs):
    plan = _plan(specs, [LG])
    assert plan.names and all(rs.DNS_NAME.match(r.host) for r in plan.names)


# --------------------------------------------------------------------- OpenWrt

MIXES = [ALL, [ROBOT], [LG], [ROKU], [LAMP], [PLUG], []]


@pytest.mark.parametrize("devices", MIXES, ids=lambda d: "+".join(x.name for x in d) or "undo")
def test_the_openwrt_script_is_valid_shell(specs, devices):
    script = rs.openwrt(_plan(specs, devices))
    done = subprocess.run(["sh", "-n"], input=script, text=True, capture_output=True, check=False)
    assert done.returncode == 0, done.stderr


# A router with a main network, an IoT network (192.168.1.50 is on it), an uplink and a VPN.
TOOLS = {
    "uci": """case "$*" in
  "-q show firewall") printf "firewall.@defaults[0]=defaults\\nfirewall.@zone[0]=zone\\n"
    printf "firewall.@zone[0].name='lan'\\nfirewall.@zone[1]=zone\\nfirewall.iot=zone\\nfirewall.vpn=zone\\n" ;;
  *"zone[0].name") echo lan ;; *"zone[1].name") echo wan ;; *"iot.name") echo iot ;; *"vpn.name") echo my-vpn ;;
  "-q get system.ntp") exit 1 ;; esac""",
    "ip": """case "$*" in
  route) printf "default via 203.0.113.1 dev eth1 \\n192.168.1.0/24 dev br-lan scope link\\n" ;;
  "route get 192.168.1.50") echo "192.168.1.50 dev br-lan.30  src 192.168.30.1 " ;;
  "route get 203.0.113.9") echo "203.0.113.9 dev eth1  src 203.0.113.2 " ;;
  "route get 192.168.7.7") echo "192.168.7.7 via 203.0.113.1 dev eth1  src 203.0.113.2 " ;;
  "route get "*) echo "$3 dev br-lan  src 192.168.1.1 " ;; esac""",
    "fw4": """case "$*" in
  "-q device br-lan") echo lan ;; "-q device br-lan.30") echo iot ;; "-q device eth1") echo wan ;; esac""",
    "nft": "exit 0",
}


def _run(folder: Path, script: str, start: str, end: str) -> str:
    """Run one part of an OpenWrt script on that pretend router. Returns what it did and said."""
    for name, body in TOOLS.items():
        _tool(folder, name, body)
    zones = script[script.index("# Which firewall zones") : script.index("# Fixed addresses")]
    names = 'u() { echo "$@"; }; say() { echo "said $*"; }; give_up() { echo "gave up: $*"; exit; }'
    done = subprocess.run(
        ["sh", "-c", f"{names}\n{zones}\n" + script[script.index(start) : script.index(end)]],
        capture_output=True, text=True, check=True, env={"PATH": f"{folder}:/usr/bin:/bin"},
    )  # fmt: skip
    return done.stdout


def test_openwrt_without_a_time_server_still_blocks(specs, tmp_path):
    said = _run(tmp_path, rs.openwrt(_plan(specs, [ROBOT])), "if ! uci -q get system.ntp", "# These ask")
    assert said.startswith("said this router has no time server")


def test_openwrt_blocks_every_way_out(specs, tmp_path):
    """A rule for the zone called "wan" alone leaves a VPN open."""
    script = rs.openwrt(_plan(specs, [ROBOT]))
    rules = _run(tmp_path, script, "# No internet", "# They still need a clock").splitlines()
    ways = [(a.split("=")[1], b.split("=")[1]) for a, b in itertools.pairwise(rules) if ".dest=" in b]
    assert ways == [("*", "lan"), ("*", "wan"), ("*", "my-vpn")]
    assert sum(r.endswith(f"src_mac={ROBOT.mac}") for r in rules) == 3
    assert sum(r.endswith("target=REJECT") for r in rules) == 3


def test_openwrt_covers_devices_on_more_than_one_network(specs, tmp_path):
    """Robots on an IoT network and a TV on the main one is a layout the guide
    recommends, and a redirect only works in the one zone it names."""
    script = rs.openwrt(_plan(specs, ALL))
    done = _run(tmp_path, script, "# They still need a clock", "# Names nobody").splitlines()
    for section in ("lb_clock", "lb_dns", "lb_dns1", "lb_dns1_2", "lb_dns2"):
        found = [line for line in done if re.match(rf"set firewall\.{section}_z\d\.src=", line)]
        assert [line.split("=")[1] for line in found] == ["iot", "lan"], section
    rules = _run(tmp_path, script, "# No internet", "# They still need a clock").splitlines()
    ways = [(a.split("=")[1], b.split("=")[1]) for a, b in itertools.pairwise(rules) if ".dest=" in b]
    assert ways == [("iot", "lan"), ("*", "wan"), ("lan", "iot"), ("*", "my-vpn")]


@pytest.mark.parametrize("ip", ["203.0.113.9", "192.168.7.7"])
def test_openwrt_refuses_a_device_that_is_not_behind_it(specs, tmp_path, ip):
    """Its rules would never see that device's traffic, and it would say "done"."""
    script = rs.openwrt(_plan(specs, [LG, rs.replace(ROBOT, ip=ip)]))
    said = _run(tmp_path, script, "# Fixed addresses", "# Fixed addresses")
    assert said == f"gave up: Roomba ({ip}) is not on a network behind this router\n"


def _options(script: str, section: str) -> dict[str, str]:
    """What an OpenWrt script sets in one section, with a list's entries joined."""
    options: dict[str, str] = {}
    for line in script.splitlines():
        verb, _, what = line.partition(f" {section}.") if f" {section}." in line else line.partition(f" '{section}.")
        if verb in ("u set", "u add_list"):
            key, value = what.rstrip("'").split("=", 1)
            options[key] = f"{options[key]} {value}" if key in options else value
    return options


def test_openwrt_lets_a_strict_network_ask_for_names_and_the_time(specs):
    """Where the devices' network can't talk to the router, a TV that was told to
    use the router's DNS got no answer at all."""
    asks = _options(rs.openwrt(_plan(specs, ALL)), "firewall.lb_ask")
    assert (asks["src"], asks["dest_port"], asks["target"]) == ("*", "53 123", "ACCEPT")
    assert "dest" not in asks  # the router itself, not a network behind it
    assert asks["src_mac"].split() == [ROBOT.mac, LG.mac]


def test_openwrt_lets_a_strict_network_reach_your_own_dns_server(specs):
    asks = _options(rs.openwrt(_plan(specs, [LAMP])), "firewall.lb_dns1_ask")
    assert (asks["dest"], asks["dest_ip"], asks["dest_port"], asks["target"]) == ("*", "192.168.1.9", "53", "ACCEPT")
    assert asks["src_mac"] == LAMP.mac
    assert "lb_dns1_ask" not in rs.openwrt(_plan(specs, [ROKU]))  # a public one is on nobody's network


def test_openwrt_hides_no_other_device_from_your_dns_server(specs, tmp_path):
    """Rewriting the sender is only needed where the server could answer the device
    itself. For the rest it would hide in the Pi-hole's log who asked."""
    done = _run(tmp_path, rs.openwrt(_plan(specs, [ROBOT, LAMP])), "# On a network it shares", "u set firewall.lb_dns6_in")
    assert "set firewall.lb_dns1_back1.src=lan" in done
    assert "set firewall.lb_dns1_back1.src_ip=192.168.1.0/24" in done
    assert "lb_dns1_back2" not in done


def test_openwrt_rules_go_first_and_are_checked_before_use(specs):
    """After one of the owner's "accept everything" rules, a block never runs."""
    script = rs.openwrt(_plan(specs, [ROBOT]))
    steps = ["u reorder", "\nuci commit", "\nfw4 -q check", "\nreload\n"]
    assert [script.index(step) for step in steps] == sorted(script.index(step) for step in steps)


def test_openwrt_swaps_its_rules_in_one_step(specs):
    """`firewall restart` drops every rule before it loads the new ones, and a
    blocked device uses the gap."""
    script = rs.openwrt(_plan(specs, ALL))
    assert "service firewall reload" in script
    assert "service firewall restart" not in script


def test_openwrt_restarts_the_clock_only_when_it_changed_it(specs):
    script = rs.openwrt(_plan(specs, [ROBOT]))
    assert '[ -z "$clock" ] || service sysntpd restart' in script
    assert "enable_server=1; clock=changed" in script


def test_openwrt_undo_adds_nothing():
    script = rs.openwrt(rs.Plan(rs.Setup("openwrt")))
    assert not re.search(r"^\s*u (set|add_list) ", script, re.M)
    assert "u delete" in script and "u del_list" in script


NEIGHBOURS = """\
192.168.1.50 dev br-lan lladdr 80:a5:89:00:00:01 STALE
192.168.1.20 dev br-lan lladdr aa:bb:cc:00:00:99 REACHABLE
fe80::1:2 dev br-lan lladdr 80:a5:89:00:00:01 ref 1 used 0/0/0 probes 4 DELAY
2001:db8:50::a1 dev br-lan  used 0/0/0 probes 3 FAILED
2001:db8:50::c3 dev br-lan lladdr AA:BB:CC:00:00:99 router REACHABLE
::ffff:1 dev br-lan lladdr aa:bb:cc:00:00:99 STALE
"""
TRACKED = "".join(
    f"ipv6     10 tcp      6 7439 ESTABLISHED src={src} dst=2001:0db8:ffff:0000:0000:0000:0000:0010 "
    f"sport=4 dport=443 packets=3 bytes=1 src=2001:0db8:ffff:0000:0000:0000:0000:0010 dst={src} [ASSURED]\n"
    for src in (
        "2001:0db8:0050:0000:0000:0000:0000:00a1",  # the sleeping robot's
        "2001:0db8:0050:0000:0000:0000:0000:00c3",  # the laptop's
        "0000:0000:0000:0000:0000:0000:ffff:0001",  # the laptop's again
    )
)


@pytest.mark.parametrize("awk", ["awk", "busybox awk"])
def test_openwrt_closes_a_sleeping_devices_connections_and_no_one_elses(specs, tmp_path, awk):
    """The router drops a device's MAC once it stops answering, and an open IPv6
    connection of a docked robot then survived the block for as long as it lived."""
    if not shutil.which(awk.split()[0]):
        pytest.skip(f"no {awk.split()[0]}")
    script = rs.openwrt(_plan(specs, [ROBOT]))
    part = script[script.index("# A connection that is already open") :].rsplit("say ", 1)[0]
    (tmp_path / "in").write_text(NEIGHBOURS + TRACKED, encoding="utf-8")
    for real, fake in (
        ("{ ip neigh; grep '^ipv6' /proc/net/nf_conntrack; }", f"cat {tmp_path}/in"),
        (" > /proc/net/nf_conntrack", ""),
        ("| awk ", f"| {awk} "),
    ):
        assert real in part
        part = part.replace(real, fake)
    done = subprocess.run(["sh", "-c", part], capture_output=True, text=True, check=True)
    assert set(done.stdout.split()) == {
        "192.168.1.50",
        "fe80::1:2",
        "2001:0db8:0050:0000:0000:0000:0000:00a1",
    }


# -------------------------------------------------------------------- RouterOS


@pytest.mark.parametrize("devices", MIXES, ids=lambda d: "+".join(x.name for x in d) or "undo")
def test_everything_added_to_routeros_can_be_found_again(specs, devices):
    """undo looks for the comment and the name, so nothing may be added without one."""
    script = rs.routeros(_plan(specs, devices, "routeros"))
    added = [line for line in script.splitlines() if re.match(r"\S.* add ", line) and line[0] in "/:"]
    assert bool(added) == any(d.ruled for d in devices)
    for line in added:
        assert 'comment="lb-setup: ' in line or " name=lb-" in line, line
    assert script.count("\n$keep mac=") == len(devices)  # these add the leases, and name them
    assert ('set $l server=$s comment="lb-setup: $name"' in script) == bool(devices)
    for line in script.splitlines():
        assert len(re.findall(r'(?<!\\)"', line)) % 2 == 0, line
    # RouterOS refuses the whole file over one escape it doesn't know, such as "\\."
    assert "\\" not in re.sub(r'\\(["\\$nrt_?]|[0-9A-F]{2})', "", script)


def test_routeros_fixes_an_address_only_where_it_works(specs):
    """A static lease holds for every DHCP server unless it names one, so a device
    moved to another network was handed an address from the old one there."""
    script = rs.routeros(_plan(specs, [ROBOT, LAMP], "routeros"))
    adds = [line for line in script.splitlines() if "[add mac-address=" in line]
    assert len(adds) == 1 and "server=$s]" in adds[0]
    assert '$keep mac=80:A5:89:00:00:01 ip=192.168.1.50 name="Roomba"' in script
    # The device's lease on a network it left stays out of this.
    sets = [line for line in script.splitlines() if re.search("dhcp-option-set=lb-", line)]
    assert sets and all("and !dynamic]" in line for line in sets)


def test_routeros_keeps_a_lease_that_is_still_right(specs):
    """Taking it out would forget when the device last used it, which is how a scan
    tells the network a device is on from the one it left."""
    script = rs.routeros(_plan(specs, [ROBOT], "routeros"))
    steps = [
        '/ip dhcp-server lease set [find where comment~"^lb-setup:"] comment="lb-old:"',
        '/ip dhcp-server lease set [find where comment="lb-old:" and mac-address=80:A5:89:00:00:01 '
        'and address=192.168.1.50] comment="lb-setup: Roomba"',
        '/ip dhcp-server lease remove [find where comment="lb-old:"]',
        "\n$keep ",
    ]
    places = [script.index(step) for step in steps]
    assert places == sorted(places)
    undo = rs.routeros(_plan(specs, [], "routeros"))
    assert steps[0] in undo and steps[2] in undo and "$keep" not in undo


def test_routeros_covers_ipv6_and_every_way_out(specs):
    script = rs.routeros(_plan(specs, [ROBOT], "routeros"))
    for family in ("ip", "ipv6"):
        rules = [x for x in script.splitlines() if x.startswith(f"/{family} firewall filter add")]
        assert any("action=reject" in x and "out-interface-list=!LAN" in x for x in rules)
        assert any("chain=forward" in x and "src-mac-address=80:A5:89:00:00:01" in x for x in rules)
    assert '"router-setup: this router has no interface list called LAN' in script


def test_routeros_lets_a_blocked_device_answer_your_other_networks(specs):
    """Refusing whatever leaves for a network outside the LAN list also refused
    the answers to a Home Assistant server on one."""
    lines = rs.routeros(_plan(specs, [ROBOT], "routeros")).splitlines()
    for family in ("ip", "ipv6"):
        answers, refuse = (x for x in lines if f"/{family} firewall filter add chain=lb-no-internet " in x)
        assert "action=return connection-state=established,related out-interface-list=!WAN" in answers
        assert answers.startswith(":if ([:len [/interface list find where name=WAN]] > 0) do={")
        assert "action=reject" in refuse


def test_routeros_lets_a_strict_network_ask_for_names_and_the_time(specs):
    script = rs.routeros(_plan(specs, ALL, "routeros"))
    for family in ("ip", "ipv6"):
        for wanted in ("protocol=udp dst-port=53,123", "protocol=tcp dst-port=53"):
            assert f"/{family} firewall filter add chain=lb-ask action=accept {wanted} " in script
        for dev in (ROBOT, LG):
            jump = "chain=input action=jump jump-target=lb-ask src-mac-address="
            assert f"/{family} firewall filter add {jump}{dev.mac.upper()} " in script


def test_routeros_lets_a_strict_network_reach_your_own_dns_server(specs):
    script = rs.routeros(_plan(specs, [LAMP], "routeros"))
    for proto in ("udp", "tcp"):
        rule = f"chain=lb-dns-1 action=accept protocol={proto} dst-port=53 dst-address=192.168.1.9 "
        assert f"/ip firewall filter add {rule}" in script
    assert f"add chain=forward action=jump jump-target=lb-dns-1 src-mac-address={LAMP.mac.upper()} " in script
    assert "jump-target=lb-dns-1" not in re.sub("nat add .*", "", rs.routeros(_plan(specs, [ROKU], "routeros")))


@pytest.mark.parametrize("version, fine", [
    ("7.25.3 (stable)", True), ("7.5 (stable)", True), ("7.16beta2 (testing)", True),
    ("7.4.1 (stable)", False), ("7.1.5 (stable)", False), ("6.49.10 (long-term)", False),
])  # fmt: skip
def test_an_old_routeros_is_refused_before_anything_changes(specs, version, fine):
    first = rs.routeros(_plan(specs, [LG], "routeros")).split(":if ", 1)[1].splitlines()[0]
    pattern = re.search(r'version\]~"([^"]+)"', first).group(1)
    assert bool(re.search(pattern, version)) is fine
    assert "Nothing was changed" in first


def test_routeros_refuses_before_it_changes_anything(specs):
    """It has no rollback, so a script that stops half way leaves its first half."""
    lines = rs.routeros(_plan(specs, ALL, "routeros")).splitlines()
    refusals = [n for n, line in enumerate(lines) if "Nothing was changed" in line]
    changes = [n for n, line in enumerate(lines) if line.startswith("/") or "do={/" in line]
    assert len(refusals) == 8 and max(refusals) < min(changes)


def test_routeros_does_not_need_a_wan_list(specs):
    """A rule that names a list the router doesn't have stops the import half way."""
    script = rs.routeros(_plan(specs, ALL, "routeros"))
    for line in script.splitlines():
        if re.search("-list=!?WAN", line):
            assert line.startswith(":if ([:len [/interface list find where name=WAN]] > 0) do={"), line


def test_routeros_hides_no_other_device_from_your_dns_server(specs):
    script = rs.routeros(_plan(specs, [LAMP], "routeros"))
    masquerades = [line for line in script.splitlines() if "action=masquerade" in line]
    assert len(masquerades) == 2
    assert all("src-address=[/ip route get $r dst-address]" in line for line in masquerades)


def test_routeros_refuses_a_device_that_is_not_behind_it(specs):
    script = rs.routeros(_plan(specs, [ROBOT, PLUG], "routeros"))
    assert ':foreach ip,name in={"192.168.1.50"="Roomba"; "192.168.1.54"="Plug"} do={' in script
    assert "is not on a network behind this router. Nothing was changed." in script


def test_routeros_keeps_the_old_block_until_the_new_one_works(specs):
    """A new rule counts for nothing for a moment after RouterOS accepts it. Taking
    the old one out first let a blocked device online for about a second."""
    script = rs.routeros(_plan(specs, ALL, "routeros"))
    steps = [
        '/ip firewall filter set [find where comment~"^lb-setup:"] comment="lb-old:"',
        "/ip firewall filter add ",
        "/ip firewall filter move ",
        ":while ((",
        '/ip firewall filter remove [find where comment="lb-old:"]',
        "/ip firewall connection remove",
        "/ipv6 firewall connection remove",
    ]
    places = [script.index(step) for step in steps]
    assert places == sorted(places)


def test_a_fixed_address_alone_touches_no_firewall(specs):
    for router, render in (("openwrt", rs.openwrt), ("routeros", rs.routeros)):
        script = render(_plan(specs, [PLUG], router))
        assert PLUG.ip in script
        assert not re.search(r"^(u (set|add_list) .?firewall|/ip(v6)? firewall \w+ add)", script, re.M)


# --------------------------------------------------------------------- dnsmasq


@pytest.mark.skipif(not shutil.which("dnsmasq"), reason="no dnsmasq")
def test_dnsmasq_accepts_its_file(specs, tmp_path):
    path = tmp_path / "lb.conf"
    path.write_text(rs.dnsmasq(_plan(specs, ALL, "dnsmasq")), encoding="utf-8")
    done = subprocess.run(["dnsmasq", "--test", "-C", str(path)], capture_output=True, text=True, check=False)
    assert done.returncode == 0, done.stderr


def test_the_dnsmasq_file_gives_each_device_its_own_lease(specs):
    text = rs.dnsmasq(_plan(specs, ALL, "dnsmasq"))
    assert f"dhcp-option=tag:lb-{ROBOT.id},option:router\n" in text  # and nothing after it
    assert f"dhcp-option=tag:lb-{LG.id},option:dns-server,0.0.0.0\n" in text
    assert f"dhcp-option=tag:lb-{ROKU.id},option:dns-server,94.140.14.14,94.140.15.15\n" in text
    assert f"dhcp-option=tag:lb-{LAMP.id},option:dns-server,192.168.1.9\n" in text


def test_the_dnsmasq_file_never_reserves_an_address_by_itself(specs):
    """dnsmasq refuses to start if one is reserved twice, and it can't tell us
    which are already taken."""
    assert not re.search(r"^dhcp-host=", rs.dnsmasq(_plan(specs, ALL, "dnsmasq")), re.M)


# ---------------------------------------------------------------- the questions


def _found(mac: str, ip: str, stem: str | None = None, name: str = "", **more) -> lan.Device:
    matches = [lan.Match(stem, "a test", lan.BY_PROBE)] if stem else []
    return lan.Device(mac, ip, name, matches=matches, **more)


def _ask(specs, devices, answers, setup=None) -> tuple[rs.Setup, list[str]]:
    """Run the questions with typed *answers*. Returns the setup and the prompts."""
    setup, queue, prompts = setup or rs.Setup("openwrt"), list(answers), []

    def read(prompt: str) -> str:
        prompts.append(prompt)
        return queue.pop(0)

    rs.Asker(setup, specs, read).all(devices)
    assert not queue, f"never asked for {queue}"
    return setup, prompts


@pytest.mark.parametrize("stem, letters", [
    ("irobot-roomba", "i"),  # its own spec says it works without the internet
    ("lg-webos", "ua"),
    ("roku-ecp", "a"),
    ("bose-soundtouch", "n"),  # a speaker that streams is useless when cut off
    ("irobot-roomba-v4", "n"),  # local control is model-specific, so do not block blindly
    (None, "n"),
])  # fmt: skip
def test_the_suggestion_never_breaks_what_a_device_is_for(specs, stem, letters):
    dev = _found("aa:bb:cc:00:00:01", "192.168.1.50", stem)
    assert rs.suggest(dev, specs, rs.known_updates(specs)) == letters


def test_enter_takes_the_suggestion_and_names_a_device_without_one(specs):
    robot = _found(ROBOT.mac, ROBOT.ip, "irobot-roomba")
    setup, prompts = _ask(specs, [robot], [""])
    assert "[i]" in prompts[0]
    assert setup.devices == [rs.replace(ROBOT, name="irobot-roomba")]


def test_letters_combine_and_nonsense_is_asked_again(specs):
    tv = _found(LG.mac, LG.ip, "lg-webos", "LG TV")
    setup, _ = _ask(specs, [tv], ["x", "in", "ud", "U, A"])
    assert setup.devices == [LG]


def test_no_updates_choice_without_a_known_update_server(specs):
    roku = _found(ROKU.mac, ROKU.ip, "roku-ecp", "Roku")
    setup, prompts = _ask(specs, [roku], ["u", "n"])
    assert setup.devices == [] and len(prompts) == 2


def test_your_own_dns_server_is_asked_for_until_it_is_an_address(specs):
    lamp = _found(LAMP.mac, LAMP.ip, None, "Lamp")
    setup, _ = _ask(specs, [lamp], ["1", "d", "pihole", "192.168.1.9"])
    assert setup.devices == [LAMP]


def test_a_number_that_is_not_on_the_list_is_asked_again(specs):
    """Dropping it quietly would leave you thinking that device was set up."""
    lamp, plug = _found(LAMP.mac, LAMP.ip, None, "Lamp"), _found(PLUG.mac, PLUG.ip, None, "Plug")
    setup, _ = _ask(specs, [lamp, plug], ["3", "y", "2, 2", "f"])
    assert setup.devices == [PLUG]


def test_the_ad_filter_is_asked_for_once(specs):
    tvs = [_found(ROKU.mac, ROKU.ip, "roku-ecp"), _found(LAMP.mac, LAMP.ip, "roku-ecp")]
    setup, _ = _ask(specs, tvs, ["", "192.168.1.9", ""])
    assert setup.ad_dns == ("192.168.1.9",)
    assert [d.block for d in setup.devices] == [("ads",), ("ads",)]


def test_saved_choices_are_the_defaults_and_absent_devices_are_kept(specs):
    saved = rs.Setup("openwrt", devices=[PLUG, LAMP, LG])
    seen = [_found(LAMP.mac, LAMP.ip, None, "Lamp"), _found(PLUG.mac, PLUG.ip, None, "Plug")]
    setup, prompts = _ask(specs, seen, ["", "", ""], saved)
    assert ["[d]" in prompts[0], "[192.168.1.9]" in prompts[1], "[f]" in prompts[2]] == [True] * 3
    assert set(setup.devices) == {PLUG, LAMP, LG}


def test_a_name_you_gave_a_device_is_kept(specs):
    saved = rs.Setup("openwrt", devices=[rs.replace(PLUG, name="Kettle")])
    setup, _ = _ask(specs, [_found(PLUG.mac, PLUG.ip, None, "ESP_A1B2C3")], [""], saved)
    assert setup.devices == [rs.replace(PLUG, name="Kettle")]


def test_the_router_home_assistant_and_this_computer_are_never_offered(specs, capsys):
    guarded = [
        _found("aa:bb:cc:00:00:0a", "192.168.1.1", "mikrotik-routeros", protected="the router"),
        _found("aa:bb:cc:00:00:0b", "192.168.1.2", None, "ha", protected="Home Assistant"),
    ]
    setup, prompts = _ask(specs, guarded, [])
    assert setup.devices == [] and prompts == []


def test_the_order_of_password_and_block_is_said_before_the_choice(specs, capsys):
    _ask(specs, [_found(ROBOT.mac, ROBOT.ip, "irobot-roomba")], ["n"])
    assert "Finish adding it in Liberated Bread before you block it" in capsys.readouterr().out


def test_a_device_without_a_mac_is_named_but_not_offered(specs, capsys):
    """The router's DNS knew its name, but nothing answered at its address."""
    asleep = _found("", ROBOT.ip, "irobot-roomba", "Roomba-3192")
    assert rs.about(asleep).endswith(", asleep or off")
    setup, prompts = _ask(specs, [asleep], [])
    assert setup.devices == [] and prompts == []
    assert "Roomba-3192 doesn't answer" in capsys.readouterr().out


# ----------------------------------------------------------- finding the devices


def _find(monkeypatch, specs, seen, names=None, leases=None, answers=()):
    """What a scan makes of an ARP table and the router's names, without a network."""
    monkeypatch.setattr(lan, "home_network", lambda _routers: HOME)
    monkeypatch.setattr(lan, "probe", lambda *_a: (list(answers), names or {}))
    monkeypatch.setattr(lan, "neighbours", lambda: list(seen))
    return rs.find_devices(rs.Setup("openwrt"), SimpleNamespace(leases=leases, seconds=0), specs)


def test_a_scan_that_finds_nobody_says_what_keeps_them_apart(monkeypatch, specs):
    devices, hint = _find(monkeypatch, specs, [lan.Device(PLUG.mac, HOME.router)])
    assert [d.protected for d in devices] == ["the router"]
    assert "on the same network" in hint and "VPN" in hint


def test_a_scan_without_the_lease_list_says_who_may_be_missing(monkeypatch, specs, tmp_path):
    seen = [lan.Device(PLUG.mac, HOME.router), lan.Device(LAMP.mac, LAMP.ip), lan.Device(LG.mac, "10.8.0.1")]
    devices, hint = _find(monkeypatch, specs, seen, {LAMP.ip: "lamp"})
    assert [(d.ip, d.hostname) for d in devices] == [(HOME.router, ""), (LAMP.ip, "lamp")]
    assert "a docked Roomba sleeps" in hint and "scan openwrt root@192.168.1.1" in hint
    leases = tmp_path / "leases"
    leases.write_text(f"1 {ROBOT.mac} {ROBOT.ip} Roomba-3192 *\n", encoding="utf-8")
    devices, hint = _find(monkeypatch, specs, seen, leases=leases)
    assert devices[0].mac == ROBOT.mac and "Something missing?" not in hint


def test_without_a_known_router_nobody_is_taken_for_it(monkeypatch, specs, tmp_path):
    """MikroTik lists a reserved address nobody has used yet without one."""
    monkeypatch.setattr(sys.modules[__name__], "HOME", rs.replace(HOME, router=""))
    leases = tmp_path / "leases"
    leases.write_text(f"0 address= mac-address={PLUG.mac} server=x last-seen=never\n", encoding="utf-8")
    ((plug,), _hint) = _find(monkeypatch, specs, [], leases=leases)
    assert (plug.mac, plug.ip, plug.protected) == (PLUG.mac, "", "")


def test_a_router_that_answers_for_others_is_listed_as_itself(monkeypatch, specs):
    """With proxy ARP every address it speaks for has the router's MAC."""
    seen = [lan.Device(PLUG.mac, "192.168.1.9"), lan.Device(PLUG.mac, HOME.router)]
    ((router,), _hint) = _find(monkeypatch, specs, seen)
    assert (router.ip, router.protected) == (HOME.router, "the router")


# ------------------------------------------------------- robots on your account

ROSIE, DUSTY, NEWEST = "3176D6C8B1234567", "A1B2C3D4E5F60718", "0F1E2D3C4B5A6978"
ON_ACCOUNT = {
    ROSIE: {"name": "Rosie", "sku": "i755840", "password": ":1:148:rosie"},
    DUSTY: {"name": "Dusty", "sku": "N185040", "password": ":1:148:dusty"},
    NEWEST: {"name": "", "sku": "ZZ99", "password": ":1:148:newest"},
}


def _sign_in(monkeypatch, robots, *refusal):
    """Have `irobot` talk to a made-up iRobot. Returns what it was sent."""
    directory = {"gigya": {"api_key": "k", "datacenter_domain": "us1.gigya.com"},
                 "current_deployment": "v1", "deployments": {"v1": {"httpBase": "https://api.example.com"}}}  # fmt: skip
    signed_in = {"errorCode": 0, "UID": "u", "UIDSignature": "s", "signatureTimestamp": "1"}
    replies = iter([directory, *(refusal or [signed_in, {"robots": robots}])])
    sent = []

    def send(*call):
        sent.append(call)
        return 200, next(replies)

    monkeypatch.setattr(rs.irobot, "sign_in", functools.partial(rs.irobot.sign_in, send=send))
    monkeypatch.setattr("builtins.input", lambda _prompt: " me@example.com ")
    monkeypatch.setattr(rs, "getpass", lambda _prompt: "account-password")
    return sent


def test_the_account_says_which_robots_can_do_without_the_cloud(monkeypatch, specs, capsys):
    sent = _sign_in(monkeypatch, ON_ACCOUNT)
    assert rs.main(["irobot"]) == 0
    assert sent[0][1].endswith("?country_code=US")  # the same wherever you live
    assert b"loginID=me%40example.com&password=account-password" in sent[1][3]
    said, path = capsys.readouterr().out, rs.OUT / "robots.yaml"
    assert "Rosie, Roomba i7 (i755840): can be controlled without iRobot's cloud\n" in said
    assert "Dusty, Roomba 505 Combo (N185040): needs iRobot's cloud, so don't block it\n" in said
    assert "model ZZ99: a model we don't know, so check" in said
    assert str(path) in said and "rosie" not in said  # where its password is, not what it is
    kept = path.read_text(encoding="utf-8")
    assert ":1:148:rosie" in kept
    assert "account-password" not in said + kept and "me@example.com" not in kept


def test_signing_in_again_adds_to_what_is_saved(monkeypatch, specs, capsys):
    """Another account of the household, or a robot that has a new name."""
    for robots in ({ROSIE: ON_ACCOUNT[ROSIE]}, {DUSTY: ON_ACCOUNT[DUSTY]}, {ROSIE: {"name": "Rose", "sku": "i755840"}}):
        _sign_in(monkeypatch, robots)
        assert rs.main(["irobot"]) == 0
    assert [r.name for r in rs.irobot.load(rs.OUT / "robots.yaml", specs)] == ["Rose", "Dusty"]


@pytest.mark.parametrize("refusal, advice", [
    ([{"errorCode": 403042, "errorDetails": "invalid loginID or password"}], "Check the email and password"),
    ([{"errorCode": 403041, "errorDetails": "Account disabled"}], "Wait ten minutes"),
    ([{"errorCode": 0, "UID": "u", "UIDSignature": "s", "signatureTimestamp": "1"},
      {"errorMessage": "No mqtt slot available"}], "Close the iRobot app"),
])  # fmt: skip
def test_a_failed_sign_in_says_what_to_do_and_forgets_nothing(monkeypatch, specs, refusal, advice):
    _sign_in(monkeypatch, ON_ACCOUNT)
    rs.main(["irobot"])
    before = (rs.OUT / "robots.yaml").read_text(encoding="utf-8")
    _sign_in(monkeypatch, {}, *refusal)
    with pytest.raises(SystemExit) as stopped:
        rs.main(["irobot"])
    said = str(stopped.value)
    assert (refusal[-1].get("errorDetails") or refusal[-1]["errorMessage"]) in said and advice in said
    assert "account-password" not in said
    assert (rs.OUT / "robots.yaml").read_text(encoding="utf-8") == before


def test_an_account_without_robots_saves_nothing(monkeypatch):
    _sign_in(monkeypatch, {})
    with pytest.raises(SystemExit, match="no robots on that account"):
        rs.main(["irobot"])
    assert not (rs.OUT / "robots.yaml").exists()


def _reply(hostname: str, **said) -> lan.Answer:
    """What a robot at ROBOT's address answers to a scan, if it is awake."""
    return lan.Answer(ROBOT.ip, "irobot-roomba", "its reply to a probe", lan.BY_PROBE, {"hostname": hostname} | said)


@pytest.fixture
def home_with_robots(monkeypatch, specs):
    """A network with two of the account's three robots on it, and a robot of somebody else's."""
    _sign_in(monkeypatch, ON_ACCOUNT)
    rs.main(["irobot"])
    seen = [
        lan.Device(PLUG.mac, HOME.router),
        lan.Device(ROBOT.mac, ROBOT.ip, "hoover"),  # the router has a name of its own for Rosie
        lan.Device(LAMP.mac, LAMP.ip, f"iRobot-{DUSTY}"),
        lan.Device(LG.mac, LG.ip, "iRobot-FFFFFFFFFFFFFFFF"),
    ]
    return lambda **more: _find(monkeypatch, specs, seen, answers=[_reply(f"Roomba-{ROSIE}")], **more)


def test_a_scan_calls_your_robots_by_name(home_with_robots, specs, capsys):
    devices, hint = home_with_robots()
    rows = {d.ip: (d.title, d.spec, rs.suggest(d, specs, {})) for d in devices}
    assert rows == {
        HOME.router: ("", None, "n"),
        ROBOT.ip: ("Rosie, Roomba i7 (i755840)", "irobot-roomba", "i"),
        LAMP.ip: ("Dusty, Roomba 505 Combo (N185040)", "irobot-roomba-v4", "n"),
        LG.ip: ("", "irobot-roomba", "i"),
    }
    assert hint.startswith("On your iRobot account, but not recognised here:\n  model ZZ99\n")
    assert "router_setup.py irobot" not in hint  # it has been asked, and doesn't know the fourth
    capsys.readouterr()
    rs.show(devices, specs)
    lines = {line.split()[1]: line for line in capsys.readouterr().out.splitlines()}
    assert lines[ROBOT.ip].endswith("hoover                        Rosie, Roomba i7 (i755840), recognised by your iRobot account")
    assert lines[LAMP.ip].endswith("recognised by your iRobot account, needs its vendor's cloud")


def test_a_robot_we_do_not_know_is_not_offered_for_blocking(monkeypatch, home_with_robots, specs, capsys):
    """Its name alone would make it a Roomba like any other, which is blocked by default."""
    devices, _ = home_with_robots(names={LAMP.ip: f"iRobot-{NEWEST}"})
    _, hint = _find(monkeypatch, specs, [lan.Device(PLUG.mac, PLUG.ip, f"iRobot-{NEWEST}")])
    ((robot,), _) = _find(monkeypatch, specs, [lan.Device(PLUG.mac, PLUG.ip, f"iRobot-{NEWEST}")])
    assert (robot.title, robot.spec) == ("model ZZ99", None)
    capsys.readouterr()
    setup, prompts = _ask(specs, [robot], ["1", ""])
    assert "[n]" in prompts[1] and setup.devices == []
    assert "Note: This is a model we don't know, so check that you can control it" in capsys.readouterr().out


def test_a_reservation_keeps_the_name_the_robot_is_recognised_by(home_with_robots, specs):
    """The router lists it under the reservation's name from then on, and that has to have its id in it."""
    devices, _ = home_with_robots()
    dusty = next(d for d in devices if d.ip == LAMP.ip)
    setup, _ = _ask(specs, [dusty], ["f"])
    assert [d.name for d in setup.devices] == [f"iRobot-{DUSTY}"]


def test_a_robots_file_edited_wrong_is_reported_before_the_scan(monkeypatch, specs):
    rs.OUT.mkdir()
    (rs.OUT / "robots.yaml").write_text("robots: 1", encoding="utf-8")
    monkeypatch.setattr(lan, "home_network", lambda _routers: pytest.fail("it looked around first"))
    with pytest.raises(SystemExit, match="robots.yaml is not laid out as it should be"):
        rs.main(["scan"])


@pytest.mark.parametrize("model, title, letter, how", [
    ("i755840", "Rosie, Roomba i7 (i755840)", "i", "recognised by its reply to a probe"),
    ("Y351020", "Rosie, Roomba 104/105 Combo (Y351020)", "n",
     "recognised by its reply to a probe, needs its vendor's cloud"),
    ("ZZ99", "Rosie, model ZZ99", "n", ""),
])  # fmt: skip
def test_a_robot_that_is_awake_needs_no_account(monkeypatch, specs, capsys, model, title, letter, how):
    """All of them answer, and a 2025 one can't be controlled without the cloud."""
    seen = [lan.Device(ROBOT.mac, ROBOT.ip)]
    answers = [_reply(f"iRobot-{ROSIE}", robotname="Rosie", sku=model)]
    (robot,), hint = _find(monkeypatch, specs, seen, answers=answers)
    assert (robot.hostname, robot.title, rs.suggest(robot, specs, {})) == (f"iRobot-{ROSIE}", title, letter)
    assert "router_setup.py irobot" not in hint
    capsys.readouterr()
    rs.show([robot], specs)
    assert f"  {title}, {how}" in capsys.readouterr().out


def test_a_roomba_that_does_not_say_its_model_points_at_the_account(monkeypatch, specs):
    asleep = [lan.Device(ROBOT.mac, ROBOT.ip, "Roomba-3192")]
    for answers in ([], [_reply("Roomba-3192")]):
        _, hint = _find(monkeypatch, specs, asleep, answers=answers)
        assert "router_setup.py irobot" in hint
    _, hint = _find(monkeypatch, specs, [lan.Device(LAMP.mac, LAMP.ip)])
    assert "router_setup.py irobot" not in hint


# --------------------------------------------------------- talking to the router


def test_ssh_leaves_the_typed_answers_alone(tmp_path):
    """ssh reads whatever stdin it is given, and once ate the answers meant for us."""
    _tool(tmp_path, "ssh", "cat >/dev/null; echo leases")
    code = "import router_setup as r; print(r.ssh([], 'h', 'c')); print('got', input())"
    done = subprocess.run(
        [sys.executable, "-c", code], input="typed\n", text=True, capture_output=True, check=False,
        cwd=Path(rs.__file__).parent, env={"PATH": f"{tmp_path}:/usr/bin:/bin"},
    )  # fmt: skip
    assert done.stdout.splitlines() == ["(0, 'leases\\n')", "got typed"], done.stderr


def test_a_router_that_refuses_is_reported_as_it_said_it(tmp_path, monkeypatch, specs, capsys):
    _tool(tmp_path, "scp", "exit 0")
    _tool(tmp_path, "ssh", 'echo "Script Error: router-setup: no LAN list. Nothing was changed."')
    monkeypatch.setenv("PATH", f"{tmp_path}:/usr/bin:/bin")
    monkeypatch.setattr("builtins.input", lambda _prompt: "y")
    rs.save(rs.Setup("routeros", "admin@192.168.1.1", devices=[ROBOT]), rs.OUT / "devices.yaml")
    assert rs.main(["apply"]) == 1
    said = capsys.readouterr().out
    assert "no LAN list" in said
    assert "Some of it may be in place" not in said


def test_what_routeros_left_alone_is_passed_on(tmp_path, monkeypatch):
    _tool(tmp_path, "scp", "exit 0")
    _tool(tmp_path, "ssh", 'echo "router-setup: Roomba: left as it is"; echo "Script file executed successfully"')
    monkeypatch.setenv("PATH", f"{tmp_path}:/usr/bin:/bin")
    done = rs.send(rs.Setup("routeros", "admin@192.168.1.1"), "")
    assert done == (True, "router-setup: Roomba: left as it is\nrouter-setup: done")


def test_nothing_is_sent_without_a_yes(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr("builtins.input", lambda _prompt: "")
    monkeypatch.setattr(rs, "send", lambda *_a: pytest.fail("sent without a yes"))
    rs.save(rs.Setup("openwrt", "root@192.168.1.1", devices=ALL), rs.OUT / "devices.yaml")
    assert rs.main(["apply"]) == 0
    assert "Nothing on the router changed" in capsys.readouterr().out
    assert rs.main(["apply", "--dry-run"]) == 0
    assert capsys.readouterr().out == (rs.OUT / "apply.sh").read_text(encoding="utf-8")


def test_stopping_half_way_does_not_claim_that_nothing_changed(tmp_path, monkeypatch, capsys):
    def stopped(*_args):
        raise KeyboardInterrupt

    monkeypatch.setattr("builtins.input", lambda _prompt: "y")
    monkeypatch.setattr(rs, "send", stopped)
    rs.save(rs.Setup("openwrt", "root@192.168.1.1", devices=[ROBOT]), rs.OUT / "devices.yaml")
    assert rs.main(["apply"]) == 1
    said = capsys.readouterr().out
    assert "undo" in said and "Nothing on the router changed" not in said


def test_an_empty_lease_list_is_pointed_out(tmp_path, monkeypatch, specs, capsys):
    """Another box gives out the addresses, so DNS set in this router's leases goes nowhere."""
    _tool(tmp_path, "ssh", "exit 0")
    monkeypatch.setenv("PATH", f"{tmp_path}:/usr/bin:/bin")
    monkeypatch.setattr(lan, "home_network", lambda _routers: HOME)
    monkeypatch.setattr(lan, "probe", lambda *_a: ([], {}))
    args = SimpleNamespace(leases=None, seconds=0)
    rs.find_devices(rs.Setup("openwrt", "root@192.168.1.1"), args, specs)
    assert "only 'i' will work" in capsys.readouterr().out


def test_without_pyyaml_it_runs_on_what_install_sh_made(tmp_path):
    (tmp_path / "scripts").mkdir()
    script = str(shutil.copy(rs.__file__, tmp_path / "scripts"))

    def run() -> subprocess.CompletedProcess:
        # -S leaves out the installed packages
        command = [sys.executable, "-S", script, "scan", "--seconds", "1"]
        return subprocess.run(command, capture_output=True, text=True, check=False)

    assert run().stderr.endswith("Run ./scripts/install.sh once to get it.\n")
    (tmp_path / ".venv" / "bin").mkdir(parents=True)
    _tool(tmp_path / ".venv" / "bin", "python", 'echo "$@"')
    assert run().stdout.split() == [script, "scan", "--seconds", "1"]


def test_no_command_at_all_shows_what_there_is(capsys):
    with pytest.raises(SystemExit) as stopped:
        rs.main([])
    assert stopped.value.code == 0
    assert "list the devices on your network" in capsys.readouterr().out


def test_a_host_that_looks_like_an_option_is_refused():
    """`-oProxyCommand=...` as a host would run a command on this computer."""
    with pytest.raises(SystemExit), rs.session("-oProxyCommand=reboot"):
        pass


def test_the_saved_choices_are_not_committed():
    """They hold the owner's MAC addresses."""
    ignored = (rs.REPO_ROOT / ".gitignore").read_text(encoding="utf-8").splitlines()
    assert f"{rs.OUT.name}/" in ignored


def test_a_mixed_family_is_told_apart_before_blocking(specs):
    """Only some V4 Roombas have local control, so the warning has to say so."""
    robot = lan.Device(ROBOT.mac, ROBOT.ip, matches=[lan.Match("irobot-roomba-v4", "", lan.BY_NAME)])
    (warning,) = rs.warnings(robot, specs)
    assert "Identify the exact model" in warning
    robot.title = "Roomba 705 Vac (W155040)"  # now that is done, and even this one still needs the cloud
    (warning,) = rs.warnings(robot, specs)
    assert "no way to do without the vendor's cloud" in warning
    for safe in (True, False):
        assert rs.needs_cloud({"local_access": {"status": "native", "internet_block_safe": safe}}) is not safe
