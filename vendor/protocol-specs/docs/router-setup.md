# Router Setup: Decide What Each Device Can Reach

`scripts/router_setup.py` finds the devices on your network, asks what each one
may do, and sets up your router to match. For each device you choose:

| Letter | What it does | Good for |
|---|---|---|
| `i` | Blocks its internet access. It still works on your own network. | Anything with local control, such as a Roomba |
| `u` | Blocks only its updates: the update servers named in its spec stop resolving, for every device that uses the router's DNS. | Keeping a local protocol without losing the vendor's app |
| `a` | Filters its ads and tracking, by giving it a DNS server that doesn't answer for ad hosts. | TVs |
| `d` | Gives it a DNS server you choose, such as your Pi-hole. | Anything you want in your own query log |
| `f` | Only fixes its address. | Adding it in the app by IP |
| `n` | Leaves it alone. | Everything else |

`u` and `a` can go together. Every device you pick also gets a fixed address (a
static DHCP lease).

It works with:

- **OpenWrt** 22.03 or newer.
- **MikroTik** RouterOS 7.5 or newer.
- **Pi-hole, or another dnsmasq box that hands out your addresses.** That box is
  not your router, so it [can only ask](#a-pi-hole-that-isnt-your-router).

For UniFi, OPNsense and other routers, follow the steps at
[liberatedbread.com/firewall](https://liberatedbread.com/firewall/).

!!! warning "Finish adding the device first"
    Some devices need their vendor's cloud once, to get a key or a password. Add
    the device in Liberated Bread before you block it, and check that you can
    control it from there. For a Roomba, that means
    [getting its password](devices/irobot-roomba.md#getting-the-password).

    **Don't block a Roomba from the 2025 line, such as a 105, 205, 405, 505 or
    705.** There is no dependable way to control one
    [without iRobot's cloud](devices/irobot-roomba-v4.md).
    [Your iRobot account](#roombas-ask-your-irobot-account) can tell you whether
    you have one.

## Look around first

Run this from a computer on the same network as your devices. The first line puts
what it needs into a folder called `.venv` here, so do that once. The second
changes nothing and needs no login.

```bash
./scripts/install.sh

python scripts/router_setup.py scan
```

```text
Looking around 192.168.1.0/24 for 6 seconds...

Devices found: 3, recognised: 2

  1  192.168.1.50     Roomba-3192000000000000       iRobot Roomba (Wi-Fi models), recognised by its name, asleep or off
  2  192.168.1.51     tv                            LG webOS TV Second Screen Protocol, recognised by its SSDP reply
  3  192.168.1.1      OpenWrt                       the router, left alone
```

It asks every device what it is, in all the ways the specs know, and it asks your
router's DNS for names. Many routers answer with the name each device gave when
it joined, so even a sleeping one can turn up.

The router's own list of devices (its DHCP leases) has all of them, asleep or not.
Reading that takes a login:

```bash
python scripts/router_setup.py scan openwrt root@192.168.1.1
python scripts/router_setup.py scan routeros admin@192.168.88.1   # MikroTik
python scripts/router_setup.py scan dnsmasq pi@192.168.1.53       # Pi-hole
python scripts/router_setup.py scan --leases dhcp.leases          # a copy of the list
```

If a device is missing:

- **It may be asleep.** A Roomba on its dock answers nothing. Press its button and
  scan again, or read the lease list.
- **This computer may be on another network.** A guest network, a VLAN, a virtual
  machine and WSL all keep the two apart, and so do some VPNs.
- **On a Mac, run it from Terminal.** Any other terminal app has to be allowed
  under System Settings, Privacy & Security, Local Network.

## Roombas: ask your iRobot account

Some Roombas can't do without iRobot's cloud. A robot that is awake tells the scan
which model it is. For one that is asleep, ask your account:

```bash
python scripts/router_setup.py irobot
```

```text
Email: me@example.com
Password:

  Rosie, Roomba i7 (i755840): can be controlled without iRobot's cloud
  Dusty, Roomba 505 Combo (N185040): needs iRobot's cloud, so don't block it
```

It asks for the email and password you use in the iRobot app, signs in once, and
doesn't keep them. What it saves in `router-setup/robots.yaml` is each robot's
name, model, software version, ID (the `blid`) and own password. **Keep that file
to yourself**: anybody on your network who has a robot's ID and password can
control it.

- `scan` and `setup` use the file from then on. They call your robots by name, and
  `setup` suggests `n` for one that needs the cloud.
- To add a robot in Liberated Bread, choose **I already have the BLID and
  password** and copy the two from the file.
- iRobot doesn't say where a robot is on your network, so the scan still has to
  find it.
- For another account, run it again. It adds to the file.
- If your network already blocks iRobot, sign in from another one.
- **Did your robot have an owner before you?** One second-hand 505 Combo dropped
  out of the iRobot app after another tool signed in the same way, three times.
  Signing out of the app on every phone, and in again, made it stay. Nobody
  knows why.

## Set it up

This needs SSH access to the router. Save the router's settings first:

```bash
ssh root@192.168.1.1 'sysupgrade -b -' > ~/openwrt-before.tar.gz
ssh admin@192.168.88.1 '/system backup save name=before-router-setup'   # MikroTik
```

`undo` takes out what this script adds, so you should never need that copy. If you
do, upload the file under System, Backup / Flash Firmware on OpenWrt, or run
`/system backup load name=before-router-setup` on MikroTik. Either way the router
restarts.

```bash
python scripts/router_setup.py setup openwrt root@192.168.1.1
python scripts/router_setup.py setup routeros admin@192.168.88.1   # MikroTik
```

It reads the lease list, looks around as above, and asks about each device it
recognises:

```text
iRobot Roomba (Wi-Fi models)   192.168.1.50   Roomba-3192000000000000   recognised by its name
  i  block its internet access
  a  filter its ads and tracking, through DNS
  d  give it a DNS server you choose, such as your Pi-hole
  f  only fix its address, so you can add it by IP
  n  leave it alone
  Letters, more than one if you like [i]:
```

Enter takes the suggestion in brackets. Devices it doesn't recognise come in a
list at the end, and you can pick any of them by number. It leaves out your
router, the computer you run it on, and Home Assistant if it announces itself.

Then it shows what will change, and asks before it touches the router. When it
is done, **restart each device you set up**, so it picks up its new lease.

`python scripts/router_setup.py check` shows how often each rule has caught
something.

## Change your mind

Your answers are saved in `router-setup/devices.yaml`. Git ignores that folder,
because it holds your own devices' addresses, and your robots' passwords if you
asked iRobot.

- Run `setup` again to go through the questions with your earlier answers filled
  in.
- Or edit the file and run `apply`. `apply --dry-run` prints the script and
  changes nothing.
- `undo` takes out everything it added, except that the router keeps offering
  the time to your network.

Everything it adds is named `lb_…` on OpenWrt and commented `lb-setup:` on
MikroTik. It leaves your own rules and the addresses you reserved yourself as
they are. If OpenWrt rejects the result, your old settings go back. MikroTik has
no such safety net, so if a run stops half way, `undo` clears it.

!!! note "Comments in OpenWrt's config files"
    OpenWrt rewrites its config files whenever anything changes them, and drops
    the comments. If you keep notes in `/etc/config/firewall`, `dhcp` or
    `system`, copy those files first. `undo` doesn't bring comments back.

## Ads on a TV

`a` sends the TV to [AdGuard's public DNS](https://adguard-dns.io/en/public-dns.html),
or to your own ad-filtering server if you give its address. It takes the ads and
tracking out of the TV's own screens as far as they come from known ad hosts. It
**can't remove ads from YouTube**, or from any app that serves them from the same
place as the video.

With AdGuard's server, AdGuard sees the names your TV looks up. With your own
Pi-hole, nobody outside does.

`u` and `a` together work differently: the router's own DNS stops answering for
the update and ad servers in the TV's spec. Only [LG's spec](devices/lg-webos.md)
lists ad servers so far. This applies to **every device that uses the router's
DNS**, not just the TV, so the script prints the names before you say yes.

## What it can't do

- **DNS inside ordinary web traffic.** A device that uses DNS over HTTPS walks
  past `u`, `a` and `d`. Only `i` stops it.
- **A changing MAC address.** The rules go by MAC, which covers IPv6 and new
  leases. Phones make up a new MAC now and then, and a rule stops matching when
  they do. The script warns you when a device uses a private address.
- **Some Wi-Fi extenders** show their own MAC for everything behind them, so
  devices there can't be told apart.
- **Another DHCP server.** If something other than your router gives out the
  addresses, only `i` works from the router. Set addresses and DNS servers where
  they are given out.
- **Remote control.** With `i`, the vendor's app stops working away from home,
  and so do voice assistants and anything else that goes through the vendor.

## What it sets on the router

For a device you block (`i`):

- It refuses everything the device sends outside your network, over IPv4 and
  IPv6, and through a VPN as well as your normal connection.
- If you have other networks, the device can answer them but can't open
  connections to them.
- On MikroTik, both go by the interface lists in its default setup. Everything in
  `LAN` counts as your network, and without a list called `WAN`, answers to
  networks outside `LAN` are refused too.
- The router answers the device's time and DNS requests, so its clock and
  schedules keep working. On MikroTik this also makes the router offer the time
  to the rest of your network, so check that the router's own clock is right.
- It closes connections the device already has open.

For a device with a DNS choice (`u`, `a`, `d`):

- Its lease names the DNS server to use.
- Lookups it sends anywhere else are redirected to that server. If the server is
  your Pi-hole and shares a network with the device, those show up in its log as
  coming from the router.
- Encrypted DNS on port 853 is refused. With `a` and `d`, so is DNS over IPv6.

## A separate network is stronger

The most solid setup is a network of its own (a VLAN) for your devices, with no
way out to the internet. One rule covers everything on it, including what you
add next year, and a hijacked device can't reach your computers.

The catch: **devices stop showing up in scans.** Announcements and broadcasts
stay inside one network, so the app can't find a device on another. Controlling
one still works, if your router lets your phone's network open connections to the
devices' network. The exception we know of is
[Samsung's TVs](devices/samsung-tizen-tv.md), which refuse connections from
another network.

Two ways around the catch:

1. **Fix each device's address** (`f` does that), and type that address into
   Home Assistant, or into the app with *Add by address*. The app has that in
   versions after 0.0.4, for any device it has Wi-Fi controls for.
2. **Relay the announcements.** Routers that do VLANs can usually repeat mDNS
   between them. That covers about six in ten of the network devices our specs
   know how to find. The rest use SSDP, WS-Discovery or a UDP broadcast, which
   take a separate broadcast relay.

This script doesn't create VLANs, but it works with the ones you have, and your
devices can be on different ones. It lets the devices you set up ask the router
for names and the time, and use a DNS server you chose, even where a network is
otherwise shut off from the router and the rest of your home.

You can also start with this script and build the separate network later. A
device you move stays blocked. Run `setup` again afterwards, so that its fixed
address and DNS server fit the new network.

## A Pi-hole that isn't your router

```bash
python scripts/router_setup.py setup dnsmasq pi@192.168.1.53
```

This writes `router-setup/apply.conf` for you to install by hand. Its first lines
say how. If you can't log in to that box from here, copy its lease list over and
pass it with `--leases` instead.

A Pi-hole isn't in the path between a device and the internet, so it can only ask.
`i` hands out a lease with no gateway, which leaves an ordinary device no way out
over IPv4. IPv6 isn't covered, and a device with a DNS server or an address of
its own built in ignores the file. Only a rule on the router stops that.

## What this has been tested on

OpenWrt 22.03.7, 24.10.4 and 25.12.7 and RouterOS 7.25.3, all in virtual
machines, with a pretend Roomba, LG TV, laptop and phone behind them. The
Pi-hole file was tried with plain dnsmasq 2.91.

The iRobot sign-in was tried on made-up replies. On iRobot's real service we only
tried an account that doesn't exist, which it refused as it should.

**Nobody has run it on a real router yet, against a real Roomba or TV, or with a
real iRobot account.** If you do, please
[tell us how it went](https://github.com/liberatedbread/liberatedbread-protocol-specs/issues).
