#!/usr/bin/env python3
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Scan a home network, then decide device by device what may reach the internet.

For each device you choose: block its internet access, block only its updates,
filter its ads, give it another DNS server, only fix its address, or leave it
alone. The script then gives each one you picked a fixed address (a static DHCP
lease), writes the firewall and DNS settings your router needs, shows what will
change, and applies it over SSH if you say yes. ``undo`` takes everything it
added out again.

Three kinds of router:

``openwrt``
    OpenWrt 22.03 or newer.
``routeros``
    MikroTik RouterOS 7.5 or newer.
``dnsmasq``
    A Pi-hole or other dnsmasq box that hands out addresses but is not the
    router. It gets a config file to install by hand. With no firewall in the
    path it can only ask a device to behave, and the file says so.

Usage::

    python scripts/router_setup.py scan                # look around, no login needed
    python scripts/router_setup.py scan openwrt root@192.168.1.1    # with the lease list
    python scripts/router_setup.py irobot              # ask iRobot which robots you have
    python scripts/router_setup.py setup openwrt root@192.168.1.1
    python scripts/router_setup.py setup routeros admin@192.168.88.1
    python scripts/router_setup.py setup dnsmasq --leases dhcp.leases
    python scripts/router_setup.py apply --dry-run     # print it, change nothing
    python scripts/router_setup.py apply
    python scripts/router_setup.py check               # is it blocking anything?
    python scripts/router_setup.py undo

Your choices are saved in ``router-setup/devices.yaml``. Edit it and run
``apply`` to change your mind. Git ignores that folder, because it holds your own
devices' addresses, and your robots' passwords once you run ``irobot``. See
docs/router-setup.md.

Rules match a device's MAC address, not its IP: that covers IPv6, where a device
picks its own addresses and changes them, and it survives a new lease.
"""

from __future__ import annotations

import argparse
import ipaddress
import itertools
import os
import re
import shlex
import socket
import subprocess
import sys
import tempfile
from collections.abc import Iterable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field, replace
from getpass import getpass
from importlib.util import find_spec
from pathlib import Path

if __name__ == "__main__" and (sys.version_info < (3, 10) or not find_spec("yaml")):
    venv = Path(__file__).resolve().parent.parent / ".venv"  # scripts/install.sh makes this
    if (venv / "bin" / "python").exists() and Path(sys.prefix) != venv:
        os.execv(venv / "bin" / "python", [str(venv / "bin" / "python"), *sys.argv])
    sys.exit("This needs Python 3.10 or newer, and PyYAML. Run ./scripts/install.sh once to get it.")

import yaml

import _irobot as irobot
import _lan_inventory as lan
from _specs import load_specs
from _token_flow import FlowError
from generate_blocklists import Rule, load_entries, select

REPO_ROOT = Path(__file__).resolve().parent.parent
OUT = REPO_ROOT / "router-setup"
LIST_URL = (
    "https://liberatedbread.github.io/liberatedbread-protocol-specs"
    "/api/v1/blocklists/devices/{spec}/updates.pihole.txt"
)

# AdGuard's public resolver that filters ads (adguard-dns.io, "Default servers").
AD_DNS = ("94.140.14.14", "94.140.15.15")
BLOCKS = ("internet", "updates", "ads")
LETTERS = {"i": "internet", "u": "updates", "a": "ads"}
# Useless without the internet, so never suggest cutting these off.
STREAMERS = {"tv", "speaker", "display"}
SUFFIX = {"openwrt": "sh", "routeros": "rsc", "dnsmasq": "conf"}


# --------------------------------------------------------------------------- model


@dataclass(frozen=True)
class Choice:
    """What to do with one device. The unit of devices.yaml."""

    mac: str
    ip: str
    name: str
    spec: str | None = None
    block: tuple[str, ...] = ()
    dns: tuple[str, ...] = ()

    @property
    def id(self) -> str:
        return self.mac.replace(":", "")

    @property
    def ruled(self) -> bool:
        """Whether it gets more than a fixed address."""
        return bool(self.block or self.dns)


@dataclass
class Setup:
    router: str
    host: str = ""
    ad_dns: tuple[str, ...] = AD_DNS
    devices: list[Choice] = field(default_factory=list)


@dataclass
class Plan:
    """The choices, sorted by what the router has to do about them."""

    setup: Setup
    offline: list[Choice] = field(default_factory=list)
    router_dns: list[Choice] = field(default_factory=list)  # must use the router's own DNS
    other_dns: dict[tuple[str, ...], list[Choice]] = field(default_factory=dict)
    names: list[Rule] = field(default_factory=list)  # blocked in the router's own DNS
    notes: list[str] = field(default_factory=list)


def make_plan(setup: Setup, specs: dict[str, dict]) -> Plan:
    plan = Plan(setup)
    for dev in setup.devices:
        if "internet" in dev.block:
            plan.offline.append(dev)
        elif dev.dns:
            plan.other_dns.setdefault(dev.dns, []).append(dev)
        elif "updates" in dev.block:
            # Update hosts are blocked by name, and no public ad filter lists
            # them, so this device has to ask a resolver we control.
            plan.router_dns.append(dev)
        elif "ads" in dev.block:
            plan.other_dns.setdefault(setup.ad_dns, []).append(dev)
    servers = {ip for ips in plan.other_dns for ip in ips}
    for dev in setup.devices:
        if dev.ruled and dev.ip in servers:
            raise SystemExit(f"{dev.name} ({dev.ip}) is a DNS server you chose. Only fix its address (f).")

    entries = load_entries(specs=specs)
    names: dict[str, Rule] = {}
    for profile in ("updates", "ads"):
        wanted = {d.spec for d in plan.router_dns if profile in d.block}
        found = select(entries, profile)
        rules = [r for r in found.block if wanted & set(r.devices)]
        names |= {r.host: r for r in rules}
        plan.notes += [text for r in rules for text in r.cautions]
        plan.notes += [
            f"{e.name} stays reachable, because {guard.device} needs {guard.name}."
            for e, guard in found.vetoed
            if e.device in wanted
        ]
        for dev in plan.router_dns:
            if profile in dev.block and not any(dev.spec in r.devices for r in rules):
                what = "update servers" if profile == "updates" else "ad servers"
                plan.notes.append(f"{dev.name}: no {what} are known, so none are blocked.")
    for host in names:
        # Pasted unquoted into RouterOS (name=HOST) and inside single quotes in
        # the OpenWrt script. Specs are validated, but a name that is not a
        # plain DNS name must never reach a root shell or the router's console.
        if not DNS_NAME.match(host):
            raise SystemExit(f"Refusing to block {host!r}: it is not a plain DNS name.")
    plan.names = [names[host] for host in sorted(names)]
    return plan


# Dot-separated labels of letters, digits, '-' and '_' (no label starts or ends
# with '-'), a top-level label that starts with a letter, 253 characters at most.
DNS_NAME = re.compile(r"(?=.{1,253}\Z)(?:(?!-)[A-Za-z0-9_-]{1,63}(?<!-)\.)+[A-Za-z][A-Za-z0-9-]{0,62}(?<!-)\Z")


def known_updates(specs: dict[str, dict]) -> dict[str, int]:
    """How many update servers each spec names; a spec with none is absent."""
    out: dict[str, int] = {}
    for rule in select(load_entries(specs=specs), "updates").block:
        for stem in rule.devices:
            out[stem] = out.get(stem, 0) + 1
    return out


# ------------------------------------------------------------------ devices.yaml


def _addresses(value: object, where: str) -> tuple[str, ...]:
    items = [value] if isinstance(value, str) else value or []
    try:
        return tuple(str(ipaddress.IPv4Address(v)) for v in items)
    except (ValueError, TypeError):
        raise SystemExit(f"{where}: {value!r} is not an IPv4 address") from None


def load(path: Path) -> Setup:
    """Read devices.yaml. It is edited by hand and ends up in a router's config,
    so every value is checked here and the renderers can trust them."""
    try:
        raw = dict(yaml.safe_load(path.read_text(encoding="utf-8")) or {})
        rows = [dict(row) for row in raw.get("devices") or []]
    except (yaml.YAMLError, TypeError, ValueError) as err:
        raise SystemExit(f"{path} is not laid out as it should be: {err}") from None
    if raw.get("router") not in SUFFIX:
        raise SystemExit(f"{path}: router must be one of {', '.join(SUFFIX)}")
    ad_dns = _addresses(raw.get("ad_dns", AD_DNS), f"{path}: ad_dns") or AD_DNS
    setup = Setup(raw["router"], str(raw.get("host") or ""), ad_dns)
    for row in rows:
        mac = lan.norm_mac(str(row.get("mac", "")))
        where = f"{path}: {row.get('name') or row.get('mac')}"
        block = tuple(row.get("block") or ())
        dns = _addresses(row.get("dns"), where)
        if not mac:
            raise SystemExit(f"{where}: not a MAC address")
        if unknown := set(block) - set(BLOCKS):
            raise SystemExit(f"{where}: can't block {', '.join(map(str, unknown))}")
        if dns and "updates" in block:
            raise SystemExit(f"{where}: {NOT_BOTH}")
        ip = _addresses(row.get("ip"), where)
        if len(ip) != 1:
            raise SystemExit(f"{where}: needs one ip")
        name = lan.clean(str(row.get("name") or "")) or "device"
        if any(mac == d.mac or ip[0] == d.ip for d in setup.devices):
            raise SystemExit(f"{where}: another device in this file has the same mac or ip")
        setup.devices.append(Choice(mac, ip[0], name, row.get("spec"), block, dns))
    return setup


NOT_BOTH = "updates are blocked in the router's own DNS, so that can't be combined with another DNS server"


def save(setup: Setup, path: Path) -> None:
    rows = []
    for d in setup.devices:
        row = {"name": d.name, "mac": d.mac, "ip": d.ip, "spec": d.spec}
        row |= {"block": list(d.block), "dns": list(d.dns)}
        rows.append({k: v for k, v in row.items() if v})
    doc = {"router": setup.router, "host": setup.host, "ad_dns": list(setup.ad_dns), "devices": rows}
    path.parent.mkdir(exist_ok=True)
    path.write_text(
        "# Written by scripts/router_setup.py. Edit it, then run: router_setup.py apply\n"
        "# block: any of internet, updates, ads. dns: servers this device should use.\n"
        + yaml.safe_dump(doc, sort_keys=False),
        encoding="utf-8",
    )


# ------------------------------------------------------------------------- OpenWrt

OPENWRT_HEAD = """\
#!/bin/sh
# Liberated Bread router setup, for OpenWrt 22.03 or newer.
# Written by scripts/router_setup.py. By hand: ssh root@<router> sh < this file
# Running it again replaces what it added before. Everything it adds is named lb_*.

say() {{ echo "router-setup: $*"; }}
command -v fw4 >/dev/null || {{ say "this needs OpenWrt 22.03 or newer. Nothing was changed."; exit 1; }}
[ -z "$(uci changes)" ] || {{ say "this router has unsaved changes (run: uci changes). Save or revert them first. Nothing was changed."; exit 1; }}

old=$(mktemp -d)
cp -p /etc/config/dhcp /etc/config/firewall /etc/config/system "$old"
clock=  # set if we change the time server: restarting it leaves it out of sync for a while
reload() {{
  service dnsmasq restart
  service firewall reload  # not restart, which drops every rule before it loads the new ones
  [ -z "$clock" ] || service sysntpd restart
}} >/dev/null 2>&1
give_up() {{
  say "$1. Putting your old settings back."
  for c in dhcp firewall system; do uci -q revert $c; done
  cp -p "$old"/* /etc/config/; rm -r "$old"; reload; exit 1
}}
u() {{ uci "$@" || give_up "the router refused: uci $*"; }}

# Take out what an earlier run added.
for c in dhcp firewall; do
  for s in $(uci -q show $c | sed -n "s/^$c\\.\\(lb_[a-z0-9_]*\\)=.*/\\1/p"); do u delete "$c.$s"; done
done
for a in $(uci -q get 'dhcp.@dnsmasq[0].address'); do
  case "$a" in /{marker}/*) u del_list "dhcp.@dnsmasq[0].address=$a" ;; esac
done
"""

OPENWRT_KEEP = """
nft list table inet fw4 >/dev/null 2>&1 || give_up "this router's firewall is not running, so it can't block anything"

# Which firewall zones these devices are in. Some may have a network of their own.
ours=
port() { ip route get "$1" | sed -n '/ via /!s/.* dev \\([^ ]*\\).*/\\1/p'; }  # nothing, if it is not on one of ours
locate() {
  dev=$(port "$2"); z=$(fw4 -q device "${dev:-none}" 2>/dev/null)
  if [ -z "$z" ] || ip route | grep -qE "^default .*dev $dev( |\\$)"; then give_up "$1 ($2) is not on a network behind this router"; fi
  case " $ours " in *" $z "*) ;; *) ours="$ours $z" ;; esac
}
LOCATE

# Fixed addresses. dnsmasq will not start if an address is reserved twice, so a
# device or address you have already reserved yourself is left as it is.
yours=$(for s in $(uci -q show dhcp | sed -n 's/^dhcp\\.\\(.*\\)=host$/\\1/p'); do
  echo " $(uci -q get "dhcp.$s.mac") $(uci -q get "dhcp.$s.ip") "; done | tr A-Z a-z)
keep() {
  case "$yours" in *" $2 "*|*" $3 "*) say "$4: you already reserved this device or address, left as it is"; return ;; esac
  u set "dhcp.$1=host"; u set "dhcp.$1.mac=$2"; u set "dhcp.$1.ip=$3"; u set "dhcp.$1.name=$4"
}"""

OPENWRT_BLOCK = """
# No internet: refuse whatever these devices send to any other zone. Not only
# "wan", because a router with a VPN has a second way out.
n=0
block() {
  n=$((n+1)); r=firewall.lb_block_$n
  u set $r=rule; u set "$r.name=lb-setup: no internet ($2)"; u set "$r.src=$1"; u set "$r.dest=$2"
  u set $r.proto=all; u set $r.target=REJECT
  for m in MACS; do u add_list "$r.src_mac=$m"; done
}
for s in $(uci -q show firewall | sed -n 's/^firewall\\.\\(.*\\)=zone$/\\1/p'); do
  z=$(uci -q get "firewall.$s.name")
  case " $ours " in
    *" $z "*) for o in $ours; do [ "$o" = "$z" ] || block "$o" "$z"; done ;;
    *) block "*" "$z" ;;
  esac
done"""

OPENWRT_CLOCK = """\
if ! uci -q get system.ntp >/dev/null; then say "this router has no time server, so blocked devices may lose their clock"
elif [ "$(uci -q get system.ntp.enable_server)" != 1 ]; then u set system.ntp.enable_server=1; clock=changed; fi"""

OPENWRT_BACK = """\
# On a network it shares with a device, that server would answer the device
# directly, and the device would drop a reply from an address it never asked.
n=0; for net in $(ip route | sed -n "s|^\\([0-9./]*\\) dev $(port SERVER) .*|\\1|p"); do n=$((n+1)); s=firewall.SECTION$n
  u set $s=nat; u set "$s.name=lb-setup: replies from SERVER"; u set "$s.src=$(fw4 -q device "$(port SERVER)")"
  u set "$s.src_ip=$net"; u set "$s.dest_ip=SERVER"; u set $s.dest_port=53; u set "$s.proto=tcp udp"
  u set $s.family=ipv4; u set $s.target=MASQUERADE
done"""

OPENWRT_TAIL = """
# Our rules go first, so an earlier rule of yours can't let the traffic through.
for s in $(uci -q show firewall | sed -n 's/^firewall\\.\\(lb_[a-z0-9_]*\\)=.*/\\1/p' | sed '1!G;h;$!d'); do u reorder "firewall.$s=0"; done
"""

OPENWRT_FINISH = """
uci commit
fw4 -q check || give_up "the firewall rejected the new rules"
reload
sleep 2
pgrep dnsmasq >/dev/null || give_up "the DHCP and DNS server did not start"
rm -r "$old"
"""

OPENWRT_FLUSH = """
# A connection that is already open outlives a new rule, so close these devices'.
# The router forgets which device has an IPv6 address once the device sleeps, so
# also close every IPv6 connection it can't put down to some other device.
{
  printf '%s\\n' ADDRESSES
  { ip neigh; grep '^ipv6' /proc/net/nf_conntrack; } | awk -v ours="MACS" '
    function full(a,    h, i, l, r, s, out) {  # "::" written out, as the connection list has it
      l = split(a, h, "::") ? split(h[1], left, ":") : 0
      r = split(h[2], right, ":")
      for (i = 1; i <= 8; i++) {
        s = "0000" (i <= l ? left[i] : i > 8 - r ? right[i - 8 + r] : "")
        out = out (i > 1 ? ":" : "") substr(s, length(s) - 3)
      }
      return out
    }
    / lladdr / {
      for (i = 2; i < NF; i++) if ($i == "lladdr") mac = tolower($(i + 1))
      if (index(ours, mac)) print $1; else if ($1 ~ /:/) other[full($1)]
      next
    }
    match($0, /src=[0-9a-f:]+/) {
      a = substr($0, RSTART + 4, RLENGTH - 4)
      if (!(a in other) && !seen[a]++) print a
    }'
} | while read -r a; do echo "$a" > /proc/net/nf_conntrack; done"""

MARKER = "liberatedbread.invalid"  # in every address= entry of ours, so undo can find it


def openwrt(plan: Plan) -> str:
    """A shell script. With no devices it only removes what an earlier one added."""
    out = [OPENWRT_HEAD.format(marker=MARKER)]
    devices = plan.setup.devices

    def add(path: str, kind: str, **options: str | Iterable[str]) -> None:
        out.append(f"u set {path}={kind}")
        for key, value in options.items():
            verb = "set" if isinstance(value, str) else "add_list"
            for v in [value] if isinstance(value, str) else value:
                out.append(f"u {verb} {shlex.quote(f'{path}.{key}={v}')}")

    def in_each_zone(section: str, kind: str, **options: str | Iterable[str]) -> None:
        """One section per zone our devices are in, because these kinds take only one source."""
        out.append(f"n=0; for z in $ours; do n=$((n+1)); s=firewall.{section}_z$n")
        out.append(f'  u set $s={kind}; u set "$s.src=$z"')
        for key, value in options.items():
            verb = "set" if isinstance(value, str) else "add_list"
            for v in [value] if isinstance(value, str) else value:
                out.append(f'  u {verb} "$s.{key}={v}"')
        out.append("done")

    def macs(group: list[Choice]) -> list[str]:
        return [d.mac for d in group]

    if devices:
        out.append(OPENWRT_KEEP.replace(
            "LOCATE", "\n".join(f"locate {shlex.quote(d.name)} {d.ip}" for d in devices)))  # fmt: skip
        out += [f"keep lb_{d.id} {d.mac} {d.ip} {shlex.quote(_hostname(d))}" for d in devices]
    if plan.offline:
        out.append(OPENWRT_BLOCK.replace("MACS", " ".join(macs(plan.offline))))
        out.append("\n# They still need a clock, so this router answers for every time server.")
        in_each_zone("lb_clock", "redirect", name="lb-setup: clock", proto="udp", src_dport="123",
                     dest_port="123", target="DNAT", family="any", src_mac=macs(plan.offline))  # fmt: skip
        out.append(OPENWRT_CLOCK)

    if group := plan.offline + plan.router_dns:
        out.append("\n# These ask this router for names, even when they have another server built in.")
        in_each_zone("lb_dns", "redirect", name="lb-setup: DNS from this router", proto="tcp udp",
                     src_dport="53", dest_port="53", target="DNAT", family="any", src_mac=macs(group))  # fmt: skip
        out.append("# A strict network of their own may not let them ask it anything, so allow just that.")
        add("firewall.lb_ask", "rule", name="lb-setup: names and time from this router", src="*",
            proto="tcp udp", dest_port="53 123", target="ACCEPT", src_mac=macs(group))  # fmt: skip
    for dev in plan.router_dns:  # 0.0.0.0 is dnsmasq's word for "me"
        add(f"dhcp.lb_dns_{dev.id}", "mac", mac=dev.mac, networkid=f"lb_{dev.id}",
            dhcp_option=["6,0.0.0.0"])  # fmt: skip

    for n, (servers, group) in enumerate(plan.other_dns.items(), 1):
        out.append(f"\n# DNS from {', '.join(servers)}: in the lease, and for devices that ignore it, by redirect.")
        for dev in group:
            add(f"dhcp.lb_dns_{dev.id}", "mac", mac=dev.mac, networkid=f"lb_{dev.id}",
                dhcp_option=[",".join(("6", *servers))])  # fmt: skip
        ask = {"proto": "tcp udp", "src_dport": "53", "dest_port": "53", "target": "DNAT", "family": "ipv4",
               "src_mac": macs(group)}  # fmt: skip
        for i, ip in enumerate(servers[1:], 2):  # already going to one of them: leave it be
            in_each_zone(f"lb_dns{n}_{i}", "redirect", name=f"lb-setup: DNS {ip}", src_dip=ip, dest_ip=ip, **ask)
        in_each_zone(f"lb_dns{n}", "redirect", name=f"lb-setup: DNS {servers[0]}", dest_ip=servers[0], **ask)
        if near := [ip for ip in servers if ipaddress.ip_address(ip).is_private]:
            # It may be on another network of yours, which a strict one can't reach.
            add(f"firewall.lb_dns{n}_ask", "rule", name=f"lb-setup: may ask {near[0]}", src="*",
                dest="*", dest_ip=near, dest_port="53", proto="tcp udp", family="ipv4", target="ACCEPT",
                src_mac=macs(group))  # fmt: skip
        if ipaddress.ip_address(servers[0]).is_private:
            out.append(OPENWRT_BACK.replace("SERVER", servers[0]).replace("SECTION", f"lb_dns{n}_back"))

    if others := [d for group in plan.other_dns.values() for d in group]:
        # Their server is an IPv4 address; without this they would ask us over IPv6.
        for name, dest in (("in", {}), ("out", {"dest": "*"})):
            add(f"firewall.lb_dns6_{name}", "rule", name=f"lb-setup: no DNS over IPv6 ({name})", src="*", **dest,
                proto="tcp udp", dest_port="53", family="ipv6", target="REJECT", src_mac=macs(others))  # fmt: skip
    if group := others + plan.router_dns:
        add("firewall.lb_dot", "rule", name="lb-setup: no encrypted DNS", src="*", dest="*",
            proto="tcp udp", dest_port="853", target="REJECT", src_mac=macs(group))  # fmt: skip

    if plan.names:
        out.append("\n# Names nobody on this network gets an answer for.")
        out.append('p=$(uci -q get "dhcp.@dnsmasq[0].port"); [ "${p:-53}" = 53 ] || give_up '
                   '"names can\'t be blocked here, because something other than dnsmasq answers DNS on this router"')  # fmt: skip
    for n, rule in enumerate(plan.names, 1):
        if rule.subdomains:
            out.append(f"u add_list 'dhcp.@dnsmasq[0].address=/{MARKER}/{rule.host}/'")
        else:
            add(f"dhcp.lb_name_{n}", "hostrecord", name=rule.host, ip=["0.0.0.0", "::"])

    out.append(OPENWRT_TAIL.rstrip() if devices else "")
    out.append(OPENWRT_FINISH.rstrip())
    if ruled := [d for d in devices if d.ruled]:
        out.append(
            OPENWRT_FLUSH.replace("ADDRESSES", " ".join(d.ip for d in ruled)).replace("MACS", " ".join(macs(ruled)))
        )
    out.append('say "done"')
    return "\n".join(out) + "\n"


def _hostname(dev: Choice) -> str:
    """The device's name in a form DHCP and DNS accept."""
    return re.sub(r"[^A-Za-z0-9-]+", "-", dev.name).strip("-") or f"device-{dev.id[-4:]}"


# ------------------------------------------------------------------------ RouterOS

ROUTEROS_HEAD = """\
# Liberated Bread router setup, for MikroTik RouterOS 7.5 or newer.
# Written by scripts/router_setup.py. By hand: copy it to the router, then
# /import file-name=apply.rsc
# Running it again replaces what it added before. Everything it adds is
# commented "lb-setup:" or named lb-*.
:if (!([/system resource get version]~"^7[.]([5-9]|[1-9][0-9])")) do={:error "router-setup: this needs RouterOS 7.5 or newer. Nothing was changed."}
"""

ROUTEROS_NEEDS_LAN = """\
:if ([:len [/interface list member find where list=LAN]] = 0) do={:error "router-setup: this router has no interface list called LAN, so I can't tell inside from outside. Add your LAN bridge to one (/interface list). Nothing was changed."}
"""

ROUTEROS_NEEDS_DEVICES = """\
:foreach ip,name in={DEVICES} do={
  :local here false
  :foreach r in=[/ip route find where connect and active and [:toip $ip] in dst-address] do={
    :local port [:tostr [/ip route get $r immediate-gw]]
    :if ([:len [/interface list member find where list=WAN and interface=$port]] = 0) do={:set here true}
  }
  :if (!$here) do={:error "router-setup: $name ($ip) is not on a network behind this router. Nothing was changed."}
}
"""

ROUTEROS_NEEDS_DNS = """\
:if (![/ip dns get allow-remote-requests]) do={:error "router-setup: this router does not answer DNS, so names can't be blocked in it. Turn on allow-remote-requests in /ip dns, with a firewall that keeps the internet out of it. Nothing was changed."}
"""

ROUTEROS_CLEAR = """
# Take out what an earlier run added. Its firewall rules stay until the new ones
# work, so that a blocked device never gets a moment online.
:foreach l in=[/ip dhcp-server lease find where dhcp-option-set~"^lb-"] do={/ip dhcp-server lease set $l dhcp-option-set=none}
/ip dhcp-server lease set [find where comment~"^lb-setup:"] comment="lb-old:"
/ip dhcp-server option sets remove [find where name~"^lb-"]
/ip dhcp-server option remove [find where name~"^lb-"]
/ip dns static remove [find where comment~"^lb-setup:"]
"""
ROUTEROS_KEEP = """
# Fixed addresses, each on its own network, so that a device you move to another one
# gets an address that works there. A lease you made static yourself is left as it is.
:local keep do={
  :local s ""
  :foreach r in=[/ip route find where connect and active and [:toip $ip] in dst-address] do={
    :foreach d in=[/ip dhcp-server find where interface=[:tostr [/ip route get $r immediate-gw]]] do={:set s [/ip dhcp-server get $d name]}
  }
  :if ($s = "") do={:put "router-setup: $name: this router doesn't give out addresses on that network, so its address is not fixed"; :return ""}
  /ip dhcp-server lease
  :if ([:len [find where !dynamic and !(comment~"^lb-setup:") and (server=$s or !(server~".")) and (mac-address=$mac or address=$ip)]] > 0) do={
    :put "router-setup: $name: you already reserved this device or address, left as it is"; :return ""
  }
  :local l [find where mac-address=$mac and address=$ip and (dynamic or comment~"^lb-setup:")]
  :if ([:len $l] = 0) do={:set l [add mac-address=$mac address=$ip server=$s]}
  make-static [find where mac-address=$mac and address=$ip and dynamic]
  set $l server=$s comment="lb-setup: $name"
}"""
ROUTEROS_FLUSH6 = """\
# The router forgets which device has an IPv6 address once the device sleeps, so
# this closes every IPv6 connection it can't put down to some other device.
:foreach c in=[/ipv6 firewall connection find] do={:do {
  :local a [:tostr [/ipv6 firewall connection get $c src-address]]
  :if ([:typeof [:find $a "/"]] = "num") do={:set a [:pick $a 0 [:find $a "/"]]}
  :local owner ""
  :foreach n in=[/ipv6 neighbor find where address=[:toip6 $a]] do={:set owner [:tostr [/ipv6 neighbor get $n mac-address]]}
  :if ($owner = "" or [:typeof [:find "MACS" $owner]] = "num") do={/ipv6 firewall connection remove $c}
} on-error={}}"""
ROUTEROS_TABLES = ("/ip firewall filter", "/ipv6 firewall filter", "/ip firewall nat", "/ipv6 firewall nat")


def routeros(plan: Plan) -> str:
    """An /import script. With no devices it only removes what an earlier one added."""
    devices = plan.setup.devices
    others = [d for group in plan.other_dns.values() for d in group]
    managed = plan.router_dns + others
    out = [ROUTEROS_HEAD]
    if devices:
        listed = "; ".join(f'"{d.ip}"="{d.name}"' for d in devices)
        out.append(ROUTEROS_NEEDS_DEVICES.replace("DEVICES", listed))
    if plan.offline:
        out.append(ROUTEROS_NEEDS_LAN)
    if plan.router_dns:
        out.append(ROUTEROS_NEEDS_DNS)
    for d in managed:
        out.append(
            f':if ([:len [/ip dhcp-server lease find where mac-address={d.mac.upper()} and dhcp-option-set~"." '
            f'and !(dhcp-option-set~"^lb-")]] > 0) do={{:error "router-setup: {d.name} already has a DHCP option '
            'set of your own. Nothing was changed."}'
        )
    for d in plan.router_dns:
        out.append(
            f":if ([:len [/ip dhcp-server network find where {d.ip} in address]] != 1) do={{:error "
            f'"router-setup: this router does not give out the address of {d.name}, so it can\'t give it a DNS '
            'server either. Nothing was changed."}'
        )
    out.append(ROUTEROS_CLEAR.rstrip())
    out += [f'{table} set [find where comment~"^lb-setup:"] comment="lb-old:"' for table in ROUTEROS_TABLES]

    lease = "/ip dhcp-server lease"
    out += [f'{lease} set [find where comment="lb-old:" and mac-address={d.mac.upper()} and address={d.ip}] '
            f'comment="lb-setup: {d.name}"' for d in devices]  # fmt: skip
    out.append(f'{lease} remove [find where comment="lb-old:"]')
    if devices:
        out.append(ROUTEROS_KEEP)
        out += [f'$keep mac={d.mac.upper()} ip={d.ip} name="{d.name}"' for d in devices]
    if managed:
        out.append("\n# Which DNS server the lease hands each one.")
    own = "[/ip dhcp-server network get [find where {ip} in address] gateway]"
    for d in managed:
        servers = next((s for s, group in plan.other_dns.items() if d in group), None)
        value = '"' + "".join(f"'{ip}'" for ip in servers) + '"' if servers else f"(\"'\" . {own.format(ip=d.ip)} . \"'\")"
        out += [
            f"/ip dhcp-server option add name=lb-{d.id} code=6 value={value}",
            f"/ip dhcp-server option sets add name=lb-{d.id} options=lb-{d.id}",
            f"{lease} set [find where mac-address={d.mac.upper()} and !dynamic] dhcp-option-set=lb-{d.id}",
        ]

    def rule(table: str, rest: str, note: str) -> None:
        out.append(f'{table} add {rest} comment="lb-setup: {note}"')

    def jump(table: str, chain: str, target: str, group: list[Choice]) -> None:
        for d in group:
            rule(table, f"chain={chain} action=jump jump-target={target} src-mac-address={d.mac.upper()}", d.name)

    f4, f6, n4, n6 = ROUTEROS_TABLES
    if plan.offline:
        out.append('\n# No internet: refuse whatever these send anywhere but the LAN. Not only "WAN",')
        out.append("# because a router with a VPN has a second way out. A network of yours that is in")
        out.append("# neither list still gets answers, so you can control them from there.")
        for table in (f4, f6):
            out.append(f":if ([:len [/interface list find where name=WAN]] > 0) do={{{table} add chain=lb-no-internet "
                       "action=return connection-state=established,related out-interface-list=!WAN "
                       'comment="lb-setup: answers to your other networks"}')  # fmt: skip
            rule(table, "chain=lb-no-internet action=reject reject-with=icmp-admin-prohibited "
                        "out-interface-list=!LAN", "no internet")  # fmt: skip
            jump(table, "forward", "lb-no-internet", plan.offline)
        out.append("\n# They still need a clock, so this router answers for every time server.")
        for table in (n4, n6):
            rule(table, "chain=lb-clock action=redirect to-ports=123 protocol=udp dst-port=123", "clock from this router")
            jump(table, "dstnat", "lb-clock", plan.offline)
        out.append(":if (![/system ntp server get enabled]) do={/system ntp server set enabled=yes "
                   "use-local-clock=yes local-clock-stratum=5}")  # fmt: skip
    if group := plan.offline + plan.router_dns:
        out.append("\n# These ask this router for names, even when they have another server built in.")
        for proto in ("udp", "tcp"):
            rule(n4, f"chain=lb-dns action=redirect to-ports=53 protocol={proto} dst-port=53", "DNS from this router")
        jump(n4, "dstnat", "lb-dns", group)
        out.append("# A strict network of their own may not let them ask it anything, so allow just that.")
        for table in (f4, f6):
            for proto, ports in (("udp", "53,123"), ("tcp", "53")):
                rule(table, f"chain=lb-ask action=accept protocol={proto} dst-port={ports}",
                     "names and time from this router")  # fmt: skip
            jump(table, "input", "lb-ask", group)
    for n, (servers, group) in enumerate(plan.other_dns.items(), 1):
        out.append(f"\n# Devices that ignore the DNS server in their lease get {servers[0]} anyway.")
        for ip in servers:
            rule(n4, f"chain=lb-dns-{n} action=accept dst-address={ip}", f"already asking {ip}")
        for proto in ("udp", "tcp"):
            rule(n4, f"chain=lb-dns-{n} action=dst-nat to-addresses={servers[0]} protocol={proto} dst-port=53",
                 f"DNS from {servers[0]}")  # fmt: skip
            if ipaddress.ip_address(servers[0]).is_private:
                # On a network it shares with a device, that server would answer the
                # device directly, and the device would drop a reply from an address
                # it never asked.
                out.append(f":foreach r in=[/ip route find where connect and active and {servers[0]} in dst-address] "
                           f"do={{{n4} add chain=srcnat action=masquerade protocol={proto} dst-port=53 "
                           f"dst-address={servers[0]} src-address=[/ip route get $r dst-address] "
                           f'comment="lb-setup: replies from {servers[0]}"}}')  # fmt: skip
        jump(n4, "dstnat", f"lb-dns-{n}", group)
        if near := [ip for ip in servers if ipaddress.ip_address(ip).is_private]:
            out.append("# It may be on another network of yours, which a strict one can't reach.")
            for ip, proto in itertools.product(near, ("udp", "tcp")):
                rule(f4, f"chain=lb-dns-{n} action=accept protocol={proto} dst-port=53 dst-address={ip}", f"may ask {ip}")
            jump(f4, "forward", f"lb-dns-{n}", group)
    if managed:
        out.append("\n# Encrypted DNS would walk past all of that, and so would DNS over IPv6.")
        for table, ports in ((f4, "853"), (f6, "53,853")):
            for proto in ("udp", "tcp"):
                rule(table, f"chain=lb-dns action=reject reject-with=icmp-port-unreachable protocol={proto} "
                            f"dst-port={ports}", "no other DNS")  # fmt: skip
            jump(table, "forward", "lb-dns", managed)
        jump(f6, "input", "lb-dns", others)
    if plan.names:
        out.append("\n# Names nobody on this network gets an answer for.")
    for r in plan.names:
        sub = " match-subdomain=yes" if r.subdomains else ""
        rule("/ip dns static", f"name={r.host}{sub} type=NXDOMAIN", ", ".join(r.devices))
    if plan.names:
        out.append("/ip dns cache flush")

    ruled = [d for d in devices if d.ruled]
    if ruled:
        out.append("\n# Our rules go first, so an earlier rule of yours can't let the traffic through.")
        yours = 'find where !dynamic and !(comment~"^lb-setup:")'  # none at all is fine too
        for table in ROUTEROS_TABLES:
            out.append(f':if ([:len [{table} {yours}]] > 0) do={{'
                       f'{table} move [find where comment~"^lb-setup:"] [:pick [{yours}] 0]}}')  # fmt: skip
        out.append("\n# RouterOS marks a new rule invalid until it is in force, which takes a moment.")
        waiting = " + ".join(f'[:len [{t} find where invalid and comment~"^lb-setup:"]]' for t in ROUTEROS_TABLES)
        out.append(f":local n 0; :while (({waiting}) > 0 and $n < 60) do={{:delay 500ms; :set n ($n + 1)}}; "
                   ':if ($n = 60) do={:error "router-setup: this router does not accept some of the new rules. '
                   'They have an I next to them in /ip firewall filter print."}')  # fmt: skip
    out += [f'{table} remove [find where comment="lb-old:"]' for table in ROUTEROS_TABLES]
    if ruled:
        out.append("\n# A connection that is already open can outlive a new rule, so close these devices'.")
        for d in ruled:
            ip = d.ip.replace(".", "\\\\.")
            out.append(f':foreach c in=[/ip firewall connection find where src-address~"^{ip}(:|\\$)"] '
                       "do={:do {/ip firewall connection remove $c} on-error={}}")  # fmt: skip
        out.append(ROUTEROS_FLUSH6.replace("MACS", " ".join(d.mac.upper() for d in ruled)))
    return "\n".join(out) + "\n"


# ------------------------------------------------------------------------- dnsmasq

DNSMASQ_HEAD = """\
# Liberated Bread router setup, for Pi-hole or another dnsmasq that does your DHCP.
# Written by scripts/router_setup.py.
#
# Install: copy it to /etc/dnsmasq.d/liberatedbread.conf, check it, then restart.
#   Pi-hole 6: turn on "misc.etc_dnsmasq_d" first (Settings, All settings).
#              pihole-FTL --test && systemctl restart pihole-FTL
#   dnsmasq:   dnsmasq --test && systemctl restart dnsmasq
# Undo: delete the file and restart.
#
# This box is not your router, so it can only ask. A device with a DNS server
# or an address of its own built in walks straight past this file. Only a
# firewall rule on the router stops that: https://liberatedbread.com/firewall/
"""


def dnsmasq(plan: Plan) -> str:
    out = [DNSMASQ_HEAD]
    for dev in plan.setup.devices:
        tag = f"lb-{dev.id}"
        servers = next((s for s, group in plan.other_dns.items() if dev in group), ())
        out += [
            f"# {dev.name}",
            "# To fix its address, remove the # below, unless you have already reserved it:",
            "# dnsmasq will not start if an address is reserved twice.",
            f"#dhcp-host={dev.mac},{dev.ip}",
            f"dhcp-mac=set:{tag},{dev.mac}",
        ]
        if dev in plan.offline:
            out += [
                "# No gateway in its lease, so it has no way out over IPv4. IPv6 is not covered.",
                f"dhcp-option=tag:{tag},option:router",
            ]
        elif servers or dev in plan.router_dns:  # 0.0.0.0 is dnsmasq's word for "me"
            out.append(f"dhcp-option=tag:{tag},option:dns-server,{','.join(servers or ('0.0.0.0',))}")
        out.append("")
    if plan.names:
        out.append("# Names nobody on this network gets an answer for.")
    for r in plan.names:
        out.append(f"address=/{r.host}/" if r.subdomains else f"host-record={r.host},0.0.0.0,::")
    return "\n".join(out).rstrip() + "\n"


RENDER = {"openwrt": openwrt, "routeros": routeros, "dnsmasq": dnsmasq}


# ----------------------------------------------------------------------------- SSH

LEASES = {
    "openwrt": "cat \"$(uci -q get 'dhcp.@dnsmasq[0].leasefile' || echo /tmp/dhcp.leases)\"",
    "routeros": "/ip dhcp-server lease print terse",
    "dnsmasq": "cat /etc/pihole/dhcp.leases /var/lib/misc/dnsmasq.leases 2>/dev/null",
}
CHECK = {
    "openwrt": "nft list ruleset | grep -F 'lb-setup:' | sed 's/^[[:space:]]*//'",
    "routeros": '/ip firewall filter print stats where comment~"^lb-setup:"; '
    '/ipv6 firewall filter print stats where comment~"^lb-setup:"; '
    '/ip firewall nat print stats where comment~"^lb-setup:"',
}


@contextmanager
def session(host: str) -> Iterator[list[str]]:
    """Options that let the ssh calls made inside share one login, and one password prompt."""
    if not host or host.startswith("-"):
        raise SystemExit("Which router? Give it as user@address, for example root@192.168.1.1")
    with tempfile.TemporaryDirectory(prefix="lb-") as d:
        share = ["-o", "ControlMaster=auto", "-o", f"ControlPath={d}/s", "-o", "ControlPersist=60"]
        opts = [] if os.name == "nt" else share
        try:
            yield opts
        finally:
            if opts:
                subprocess.run(["ssh", *opts, "-O", "exit", host], capture_output=True, check=False)


def ssh(opts: list[str], host: str, command: str, stdin: str | None = None) -> tuple[int, str]:
    """Run one command on the router. ssh itself asks for any password or host key.

    It asks on the terminal, not on stdin, and must never be left holding ours:
    it would swallow the answers meant for our own questions.
    """
    done = subprocess.run(
        ["ssh", *opts, host, command], input=stdin or "", text=True, stdout=subprocess.PIPE, check=False
    )
    if done.returncode == 255:  # ssh's own failure, already explained on stderr
        raise SystemExit(f"Could not log in to {host}, or lost the connection to it.")
    return done.returncode, done.stdout.replace("\r", "")


def send(setup: Setup, script: str) -> tuple[bool, str]:
    """Apply a script to the router. Returns whether it took, and what the router said."""
    with session(setup.host) as opts:
        if setup.router == "openwrt":
            code, text = ssh(opts, setup.host, "sh -s", script)
            return code == 0, text.strip()
        with tempfile.TemporaryDirectory(prefix="lb-") as d:
            path = Path(d) / "lb-setup.rsc"
            path.write_text(script, encoding="utf-8")
            where = setup.host.removeprefix("ssh://")
            to = f"scp://{where}/lb-setup.rsc" if where != setup.host else f"{where}:lb-setup.rsc"
            copy = ["scp", "-q", *opts, str(path), to]
            if subprocess.run(copy, stdin=subprocess.DEVNULL, check=False).returncode:
                raise SystemExit(f"Could not copy the script to {setup.host}.")
        _, text = ssh(opts, setup.host, "/import file-name=lb-setup.rsc")
        ssh(opts, setup.host, '/file remove [find where name="lb-setup.rsc"]')
        if "executed successfully" not in text:
            return False, text.strip()
        said = [line for line in text.splitlines() if line.startswith("router-setup:")]
        return True, "\n".join([*said, "router-setup: done"])


# ------------------------------------------------------------------------ talking


def title(dev: lan.Device, specs: dict[str, dict]) -> str:
    if dev.title:
        return dev.title
    if dev.spec:
        return specs[dev.spec]["device"].get("name", dev.spec)
    return "Unknown device"


def about(dev: lan.Device) -> str:
    if dev.spec and dev.best:
        return f"recognised by {dev.best.how}" + (", asleep or off" if not dev.mac else "")
    if dev.private_mac:
        return "private MAC address, so often a phone or laptop"
    maybe = sorted({m.spec for m in dev.matches})
    hint = f"; could be {' or '.join(maybe[:3])}" if maybe else ""
    return f"network chip by {dev.vendor or 'an unknown maker'}{hint}"


def show(devices: list[lan.Device], specs: dict[str, dict], first: int = 1) -> None:
    for n, dev in enumerate(devices, first):
        what = [title(dev, specs), about(dev)] if dev.spec or not dev.protected else []
        what += ["needs its vendor's cloud"] if dev.spec and needs_cloud(specs[dev.spec]) else []
        what += [f"{dev.protected}, left alone"] if dev.protected else []
        print(f"{n:3}  {dev.ip or '?':15}  {(lan.clean(dev.hostname) or '-')[:28]:28}  {', '.join(what)}")


def suggest(dev: lan.Device, specs: dict[str, dict], updates: dict[str, int]) -> str:
    """The letters offered as the default. Cautious: only what the spec backs."""
    if not dev.spec:
        return "n"
    spec = specs[dev.spec]
    category = spec["device"].get("category")
    if category == "tv":
        return "ua" if dev.spec in updates else "a"
    access = spec.get("local_access") or {}
    native = access.get("status") == "native"
    block_safe = access.get("internet_block_safe", True)
    if native and block_safe and category not in STREAMERS | {"network"}:
        return "i"
    return "u" if dev.spec in updates else "n"


CHECK_FIRST = "a model we don't know, so check that you can control it from Liberated Bread before you block it"


def needs_cloud(spec: dict) -> bool:
    """Whether its spec knows no way for every model of it to do without the vendor."""
    access = spec.get("local_access") or {}
    return (
        bool((spec.get("cloud") or {}).get("required"))
        or access.get("status") == "none_known"
        or access.get("internet_block_safe") is False
    )


def warnings(dev: lan.Device, specs: dict[str, dict]) -> list[str]:
    """What to know before cutting this device off."""
    if not dev.spec:
        return [f"This is {CHECK_FIRST}."] if dev.title else []
    out, spec = [], specs[dev.spec]
    mixed = (spec.get("local_access") or {}).get("internet_block_safe") is False
    if spec["device"].get("category") in STREAMERS:
        out.append("Streaming apps on it need the internet, so 'i' stops those too.")
    if mixed and not dev.title:  # with a title, we know which model it is
        out.append("Local control is model-specific. Identify the exact model before blocking it; some variants need the vendor's cloud.")
    elif needs_cloud(spec):
        out.append("Its spec knows no way to do without the vendor's cloud. Blocked, it may do nothing.")
    elif any(m.get("cloud") for m in (spec["device"].get("setup") or {}).get("methods") or []):
        out.append(
            "Finish adding it in Liberated Bread before you block it, and check that you can control it "
            "from there: some of its setup goes through the vendor's cloud, and some models can't do "
            f"without it. See device-specs/devices/{dev.spec}.yaml."
        )
    return out


class Asker:
    """The questions. Everything it learns ends up in a Setup."""

    def __init__(self, setup: Setup, specs: dict[str, dict], read=input) -> None:
        self.setup, self.specs, self.read = setup, specs, read
        self.updates = known_updates(specs)
        self.asked_ad_dns = setup.ad_dns != AD_DNS

    def servers(self, prompt: str) -> tuple[str, ...]:
        while True:
            text = self.read(prompt).replace(",", " ").split()
            try:
                return tuple(str(ipaddress.IPv4Address(t)) for t in text)
            except ValueError:
                print("  That is not an IPv4 address, for example 192.168.1.53.")

    def device(self, dev: lan.Device, saved: Choice | None) -> Choice | None:
        """Ask about one device. None means leave it alone."""
        count = self.updates.get(dev.spec or "", 0)
        print(f"\n{title(dev, self.specs)}   {dev.ip}   {lan.clean(dev.hostname)}   {about(dev)}")
        print("  i  block its internet access")
        if count:
            print(f"  u  block only its updates ({count} update server{'s' * (count > 1)} known)")
        print("  a  filter its ads and tracking, through DNS")
        print("  d  give it a DNS server you choose, such as your Pi-hole")
        print("  f  only fix its address, so you can add it by IP")
        print("  n  leave it alone")
        for text in warnings(dev, self.specs):
            print(f"  Note: {text}")
        if dev.private_mac:
            print("  Note: it uses a private MAC address. If that changes, these rules stop matching it.")
        default = _letters(saved) if saved else suggest(dev, self.specs, self.updates)
        while True:
            pick = set(self.read(f"  Letters, more than one if you like [{default}]: ").lower()) - {" ", ","}
            pick = pick or set(default)
            if pick - set("iuadfn") or (pick & {"f", "n"} and len(pick) > 1):
                print("  Use the letters above, for example ua.")
            elif "u" in pick and not count and "i" not in pick:
                print("  No update servers are known for this one. 'i' is the sure way to stop updates.")
            elif {"u", "d"} <= pick and "i" not in pick:
                print(f"  Not both: {NOT_BOTH}.")
                print(f"  If that server is your own, block updates there with {LIST_URL.format(spec=dev.spec)}")
            else:
                break
        if "n" in pick:
            return None
        if "i" in pick:
            pick = {"i"}  # covers the rest
        dns: tuple[str, ...] = ()
        if "d" in pick:
            old = saved.dns if saved else ()
            dns = self.servers(f"  DNS server address{f' [{old[0]}]' if old else ''}: ") or old
            if not dns:
                print("  No server given, so it is left alone.")
                return None
        elif pick == {"a"} and not self.asked_ad_dns:
            self.asked_ad_dns = True
            self.setup.ad_dns = (
                self.servers("  Your own ad-filtering DNS server (a Pi-hole, say), or Enter for AdGuard's public one: ")
                or AD_DNS
            )
        name = (saved.name if saved else lan.clean(dev.hostname)) or dev.spec or f"device-{dev.mac[-5:].replace(':', '')}"
        block = tuple(LETTERS[c] for c in "iua" if c in pick and not (dns and c == "a"))
        return Choice(dev.mac, dev.ip, name, dev.spec, block, dns)

    def all(self, devices: list[lan.Device]) -> None:
        """Every recognised device in turn, then any others you pick by number."""
        saved = {c.mac: c for c in self.setup.devices}
        for dev in devices:
            if not dev.mac:
                print(f"\n{lan.clean(dev.hostname)} doesn't answer, so its MAC address isn't known yet.")
                print("Wake it up and run setup again.")
        open_ = [d for d in devices if d.ip and d.mac and not d.protected]
        first = [d for d in open_ if d.spec or d.mac in saved]
        rest = [d for d in open_ if d not in first]
        for dev in first:
            self.keep(saved, dev)
        if rest:
            print("\nEverything else:")
            show(rest, self.specs)
            for n in self.numbers(len(rest)):
                self.keep(saved, rest[n - 1])
        self.setup.devices = list(saved.values())

    def numbers(self, last: int) -> list[int]:
        while True:
            picked = self.read("Numbers of any you want to set up too, or Enter for none: ")
            picked = dict.fromkeys(picked.replace(",", " ").split())
            if picked.keys() <= {str(n) for n in range(1, last + 1)}:
                return [int(n) for n in picked]
            print(f"  Use the numbers in the list, for example {last}, or just press Enter.")

    def keep(self, saved: dict[str, Choice], dev: lan.Device) -> None:
        choice = self.device(dev, saved.pop(dev.mac, None))
        if choice:
            saved[dev.mac] = choice


def _letters(choice: Choice) -> str:
    return ("".join(k for k, v in LETTERS.items() if v in choice.block) + "d" * bool(choice.dns)) or "f"


def summary(plan: Plan) -> list[str]:
    """What will change, in words."""
    out = []
    for d in plan.setup.devices:
        servers = next((s for s, group in plan.other_dns.items() if d in group), None)
        what = ["fixed address"] if plan.setup.router != "dnsmasq" else []
        if d in plan.offline:
            what.append("no internet")
        elif servers:
            what.append(f"DNS from {', '.join(servers)}" + (" (filters ads)" if "ads" in d.block else ""))
        elif d.block:
            what.append(" and ".join(d.block) + " blocked in the router's DNS")
        out.append(f"  {d.name} ({d.ip}): {', '.join(what) or 'address not fixed yet, see the file'}")
    if plan.offline and plan.setup.router != "dnsmasq":
        out.append("  The router serves time to your network, so blocked devices keep their clock.")
    if plan.names:
        out += ["", "These names stop working for every device that uses the router's DNS:"]
        out.append("  " + ", ".join(r.host for r in plan.names))
    return out + [f"Note: {text}" for text in plan.notes]


# ------------------------------------------------------------------------ commands


def name_robots(
    devices: list[lan.Device], answers: list[lan.Answer], robots: list[irobot.Robot], specs: dict[str, dict]
) -> list[irobot.Robot]:
    """Say which devices are which robots. Returns those on the iRobot account that aren't there."""
    replies = {a.ip: a for a in answers if a.spec == irobot.SPECS[0]}
    seen = set()
    for dev in devices:
        reply = replies.get(dev.ip)
        names = f"{dev.hostname} {reply.name if reply else ''}"  # the router may have a name of its own for it
        if robot := next((r for r in robots if r.goes_by(names)), None):
            seen.add(robot.blid)
            how, rank = "your iRobot account", lan.BY_ACCOUNT
        elif reply and (robot := irobot.introduced(reply.said, specs)):
            how, rank = reply.how, reply.rank
        else:
            continue
        dev.title = robot.title
        # Every Roomba answers to the same name and probe, so now the model decides, and we may not know it.
        dev.matches = [lan.Match(robot.spec, how, rank)] if robot.spec else []
    return [robot for robot in robots if robot.blid not in seen]


def find_devices(
    setup: Setup, args: argparse.Namespace, specs: dict[str, dict]
) -> tuple[list[lan.Device], str]:
    """What is on the network, and a hint about what may be missing from it."""
    robots = irobot.load(OUT / "robots.yaml", specs)
    leases: list[lan.Device] = []
    if args.leases:
        leases = lan.parse_leases(Path(args.leases).read_text(encoding="utf-8", errors="replace"))
    elif setup.host:
        print(f"Reading the lease list from {setup.host}...")
        with session(setup.host) as opts:
            leases = lan.parse_leases(ssh(opts, setup.host, LEASES[setup.router])[1])
        if not leases and setup.router == "dnsmasq":
            print("  It is empty. Is this the box that gives out your addresses?")
        elif not leases:
            print("  It is empty, so something else gives out your addresses. From here, only 'i' will work.")
    routers = []
    if setup.host:
        address = setup.host.removeprefix("ssh://").rsplit("@", 1)[-1].split(":")[0]
        try:
            routers.append(socket.gethostbyname(address))
        except OSError:
            pass  # an ssh alias; the router is not one of its own DHCP clients anyway
    here = lan.home_network(routers)
    if not here:
        raise SystemExit("This computer isn't on a network, so there is nothing to look at.")
    print(f"Looking around {here.net} for {args.seconds:g} seconds...")
    known = [d.ip for d in leases if re.fullmatch(r"\d+(\.\d+){3}", d.ip)]
    answers, names = lan.probe(specs, args.seconds, here, known)
    near = sorted((d for d in lan.neighbours() if d.ip in here), key=lambda d: d.ip != here.router)
    protect = {ip: "the router" for ip in [*routers, here.router] if ip} | {here.me: "this computer"}
    devices = lan.inventory(leases, near, answers, specs, protect, names)
    hints = []
    if absent := name_robots(devices, answers, robots, specs):
        hints.append("On your iRobot account, but not recognised here:\n" + "\n".join(f"  {r.title}" for r in absent))
    if not robots and any(d.spec in irobot.SPECS and not d.title for d in devices):
        hints.append(
            "Some Roombas can't do without iRobot's cloud, and one here didn't say which model it is.\n"
            "Wake it and scan again, or ask your iRobot account:\n"
            "  python scripts/router_setup.py irobot"
        )
    if all(d.protected for d in devices):
        hints.append(
            "Nothing else answered. Is this computer on the same network as your devices?\n"
            "A guest network, a VPN, a virtual machine or WSL keeps it apart from them."
        )
    elif not leases:
        hints.append(
            "Something missing? A device that is asleep doesn't answer, and a docked Roomba sleeps.\n"
            "Press its button and scan again. Or read the list your router keeps, which has them all.\n"
            "For OpenWrt (docs/router-setup.md has MikroTik and Pi-hole):\n"
            f"  python scripts/router_setup.py scan openwrt root@{here.router or '192.168.1.1'}"
        )
    return devices, "\n\n".join(hints)


def cmd_scan(args: argparse.Namespace) -> int:
    specs = load_specs()
    devices, hint = find_devices(Setup(args.router or "openwrt", args.host or ""), args, specs)
    known = sum(d.spec is not None for d in devices)
    print(f"\nDevices found: {len(devices)}, recognised: {known}\n")
    show(devices, specs)
    if hint:
        print(f"\n{hint}")
    return 0


def cmd_irobot(args: argparse.Namespace) -> int:
    path, specs = OUT / "robots.yaml", load_specs()
    saved = irobot.load(path, specs)
    print("This signs in to your iRobot account to see which robots are on it. The account's")
    print("password goes to iRobot's sign-in and nowhere else, and it is not saved.")
    try:
        found = irobot.sign_in(input("Email: ").strip(), getpass("Password: "), specs)
    except FlowError as err:
        raise SystemExit(f"\nThat didn't work: {err}\n{irobot.ADVICE.get(err.meaning, irobot.OTHER_ADVICE)}") from None
    if not found:
        raise SystemExit("\nThere are no robots on that account.")
    print()
    for robot in found:
        if not robot.spec:
            verdict = CHECK_FIRST
        elif needs_cloud(specs[robot.spec]):
            verdict = "needs iRobot's cloud, so don't block it"
        else:
            verdict = "can be controlled without iRobot's cloud"
        print(f"  {robot.title}: {verdict}")
    irobot.save(list({robot.blid: robot for robot in [*saved, *found]}.values()), path)
    print(f"\nSaved in {path}, with each robot's own password, so keep that file to yourself.")
    if any(robot.spec == irobot.SPECS[0] for robot in found):
        print('To add one in Liberated Bread, choose "I already have the BLID and password" and copy them from there.')
    print("Next, find them on your network: python scripts/router_setup.py scan")
    return 0


def cmd_setup(args: argparse.Namespace) -> int:
    path = OUT / "devices.yaml"
    setup = load(path) if path.exists() else Setup(args.router)
    setup.router, setup.host = args.router, args.host or ""
    specs = load_specs()
    devices, hint = find_devices(setup, args, specs)
    print(f"\nDevices found: {len(devices)}\n")
    show(devices, specs)
    if hint:
        print(f"\n{hint}")
    if all(d.protected for d in devices):
        return 1
    Asker(setup, specs).all(devices)
    save(setup, path)
    print(f"\nSaved your choices in {path}")
    return cmd_apply(args)


def cmd_apply(args: argparse.Namespace) -> int:
    setup = load(_saved())
    plan = make_plan(setup, load_specs())
    script = RENDER[setup.router](plan)
    if args.dry_run:
        print(script, end="")
        return 0
    print("\nWhat will change:")
    print("\n".join(summary(plan)) or "  nothing is set up, so this only removes earlier changes")
    return _write_and_send(setup, script, "apply")


def cmd_undo(args: argparse.Namespace) -> int:
    setup = load(_saved())
    script = RENDER[setup.router](Plan(replace(setup, devices=[])))
    if args.dry_run:
        print(script, end="")
        return 0
    if setup.router == "dnsmasq":
        print("Delete /etc/dnsmasq.d/liberatedbread.conf on that box and restart it.")
        return 0
    print("This removes everything router_setup.py added. The router keeps serving time to your LAN.")
    print("Your choices stay saved, so 'apply' puts them back.")
    return _write_and_send(setup, script, "undo")


def _saved() -> Path:
    path = OUT / "devices.yaml"
    if not path.exists():
        raise SystemExit("Nothing is set up yet. Start with: python scripts/router_setup.py setup")
    return path


def _write_and_send(setup: Setup, script: str, name: str) -> int:
    path = OUT / f"{name}.{SUFFIX[setup.router]}"
    path.write_text(script, encoding="utf-8")
    print(f"\nThe script is in {path}")
    if setup.router == "dnsmasq" or not setup.host:
        print("Its first lines say how to install it.")
        return 0
    if input(f"Run it on {setup.host} now? [y/N] ").strip().lower() not in ("y", "yes"):
        print("Not run. Nothing on the router changed.")
        return 0
    try:
        ok, said = send(setup, script)
    except KeyboardInterrupt:
        print("\nStopped, but the router may have done it already. To clear it: python scripts/router_setup.py undo")
        return 1
    print(said)
    if not ok:
        # OpenWrt's script puts everything back by itself. RouterOS has no
        # rollback, so a script that stops half way leaves its first half.
        if setup.router == "routeros" and "Nothing was changed" not in said:
            print("Some of it may be in place. To clear that: python scripts/router_setup.py undo")
        return 1
    if name == "apply":
        print("Now restart each device you set up, so it picks up its new lease.")
        if any("internet" in d.block for d in setup.devices):
            print("Blocked devices now take their time from this router, so check that its own clock is right.")
    return 0


def cmd_check(args: argparse.Namespace) -> int:
    setup = load(_saved())
    if setup.router not in CHECK:
        raise SystemExit("A dnsmasq box has no firewall to ask. Look at its query log instead.")
    with session(setup.host) as opts:
        _, text = ssh(opts, setup.host, CHECK[setup.router])
    if not text.strip():
        print("None of our rules are on the router. Run: python scripts/router_setup.py apply")
        return 1
    print(text.strip())
    print("\nThe packet counts show what each rule has caught since the router last loaded it.")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Decide which devices on your network reach the internet.")
    sub = parser.add_subparsers(dest="command", required=True, metavar="command")
    for name, run, what in (
        ("scan", cmd_scan, "list the devices on your network"),
        ("setup", cmd_setup, "choose what each device may reach, and set up your router"),
    ):
        p = sub.add_parser(name, help=what)
        p.set_defaults(run=run, dry_run=False)
        p.add_argument("router", choices=SUFFIX, nargs="?" if name == "scan" else None)
        p.add_argument("host", nargs="?", help="how ssh reaches it, for example root@192.168.1.1")
        p.add_argument("--leases", help="read a saved lease list instead of logging in")
        p.add_argument("--seconds", type=float, default=6, help="how long to look (default 6)")
    for name, run, what in (
        ("apply", cmd_apply, "send the choices you saved to the router again"),
        ("undo", cmd_undo, "take everything out of the router again"),
    ):
        p = sub.add_parser(name, help=what)
        p.set_defaults(run=run)
        p.add_argument("--dry-run", action="store_true", help="print the script, change nothing")
    sub.add_parser("check", help="ask the router whether it is blocking anything").set_defaults(run=cmd_check)
    sub.add_parser("irobot", help="ask your iRobot account which robots you have").set_defaults(run=cmd_irobot)
    args = parser.parse_args((sys.argv[1:] if argv is None else argv) or ["--help"])
    try:
        return args.run(args)
    except (KeyboardInterrupt, EOFError):
        print("\nStopped. Nothing on the router changed.")
        return 1


if __name__ == "__main__":
    sys.exit(main())
