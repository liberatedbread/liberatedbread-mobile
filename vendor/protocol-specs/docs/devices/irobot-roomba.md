# iRobot Roomba (Wi-Fi models)

> **Status**: Local protocol documented from public reverse engineering; not replayed against hardware here
> **Protocol**: WiFi (MQTT over TLS, TCP 8883, on the robot itself)
> **Manufacturer**: iRobot — Chapter 11 filed 2025-12-14, acquired by Picea Robotics 2026-01-23
> **Manufacturer Status**: Active (company alive; the local protocol is what's endangered)

## Overview

Wi-Fi Roombas run an **MQTT broker on the robot itself** — TLS on TCP 8883,
username = the robot's BLID, password = a per-device secret you can pull off
the robot without an iRobot account. It is the same channel the vendor app uses
when the phone is on the LAN, so local control is not a scraped-together
fallback: it is the primary interface, and it keeps working with the robot
firewalled off the internet entirely.

!!! info "This is dorita980's work"
    Every byte on this page was recovered by
    [koalazak/dorita980](https://github.com/koalazak/dorita980) (Node.js, MIT) —
    the UDP-5678 discovery probe, the password-disclosure magic packet and its
    reply offsets, the MQTT-over-TLS session, the `cmd`/`delta` vocabulary and
    the account route to the credentials. Its README is the authoritative text;
    this page transcribes it into our format.
    [pschmitt/roombapy](https://github.com/pschmitt/roombapy) carries the same
    protocol into Python and backs Home Assistant's `roomba` integration. If
    you want a *supported, hardware-tested* client, use one of those — this
    document exists to describe the protocol, not to compete with the people
    who worked it out.

Covered: the Wi-Fi models of the **600, 800 and 900 series**, the **e, i, j and s
series**, the **Combo j7, j9, 10 Max and Essential**, the **Vac Essential**, and
the **Braava jet m6**. The spec's `variants` lists them by the first two
characters of iRobot's model number. The m6 shares discovery, credentials and MQTT
framing, but vacuum-only commands, bin sensors and settings are not implied for it.

!!! danger "The 2025 line has no local control to rely on"
    That is the "V4 protocol" reboot, such as the Roomba **105, 205, 405, 505 and
    705**. Owners of a 104 and a 105 found that they **refuse** connections on
    8883. Connection refused, not a timeout: there is nothing listening. The
    account route still returns a password, but it doesn't get you local control.
    The one exception so far is the **Max 705 Vac**: it has a local broker, but only
    one public client, with special TLS settings, is reported to get in. If you are buying a robot to
    control locally, pick one from the list above.
    [iRobot Roomba V4](irobot-roomba-v4.md) has the whole list, what is known about
    the 705, and the cloud protocol these models use.

    **Go by the model number, not the name.** Two robots are sold as "Roomba 675".
    The one from the 600 series (`R675…`) works locally, and the 2025 Combo
    (`V1…`) doesn't. A robot that is awake gives its number as `sku` in the reply
    below, and [your iRobot account](../router-setup.md#roombas-ask-your-irobot-account)
    has it too.

    **An answer to the discovery below doesn't prove local control.** A 104
    Combo [answered it](https://community.home-assistant.io/t/1017110) and had
    no open port. Its reply says `"ver":"4"`, but that doesn't single these
    models out: a j7+ with a working local broker
    [says so too](https://github.com/home-assistant/core/issues/112544).

!!! warning "One local client at a time"
    The robot accepts a single local MQTT connection, and a new one evicts the
    old. A client that holds the socket open locks the owner out of their own
    app. Connect, read, act, disconnect — that is why Home Assistant's
    integration is `iot_class: local_polling` and why dorita980 tells callers to
    `.end()` after a command.

## Discovery

Broadcast the nine ASCII bytes `irobotmcs` to `255.255.255.255:5678`. An
**awake** iRobot robot on the segment answers with a JSON datagram sent back to
whatever UDP source port the probe came from — dorita980 binds and sends from
5678, so its replies land on 5678; roombapy sends from an ephemeral port and
reads the reply there. Either works. Send the probe more than once: UDP is
lossy, and a dropped probe is a robot never found.

!!! warning "A docked, idle robot answers nothing"

    A robot that has been docked and idle goes silent on the LAN — it will not
    answer this probe, an mDNS query, or a TCP connection to 8883. Wake it first
    (press a button, or hold CLEAN for ~20 seconds to reboot it) and probe
    within the wake window. This is the single most common reason a scan of a
    segment that provably has robots on it comes back empty.

    iRobot's app can still start such a robot, because it doesn't go through the
    LAN. The robot keeps a connection to iRobot's cloud, and the command comes
    down that. We know of no documented way to wake one from the LAN. Its name
    and address stay in your router's DHCP lease list all the while.

The reply:

```json
{
  "ver": "3",
  "hostname": "Roomba-3192000000000000",
  "robotname": "Robot",
  "ip": "192.168.1.50",
  "mac": "12:12:12:12:12:12",
  "sw": "v2.4.16-126",
  "sku": "R980020",
  "nc": 0,
  "proto": "mqtt"
}
```

`hostname` is the identity carrier: it is `Roomba-<blid>` (or `iRobot-<blid>` on
Braava and newer Roombas), so **the BLID is the substring after the first hyphen** — and the BLID
is the MQTT username. A datagram whose hostname starts with neither prefix is
not a robot; the probe reaches every host on the segment, so filter on it.

Send the probe more than once. UDP is lossy, and a dropped datagram is a robot
never found. If you know the robot's address, send the probe there as well: Home
Assistant does, up to seven times, six seconds apart. Broadcasts get lost on
Wi-Fi, and a firewall on your computer lets an answer in only from an address it
saw you ask. Robots answer the probe but do not beacon on their own, so a
consumer that only listens finds nothing — the spec's discovery method records
that as `passive_ok: false`.

!!! warning "Port 5678 is shared with MikroTik MNDP"
    MikroTik's neighbour-discovery protocol ([mikrotik-routeros](mikrotik-routeros.md))
    uses the same UDP port, so one broadcast draws replies from both and a
    consumer scanning for either will see the other's datagrams. They are told
    apart by the *shape* of the reply, not by the port: MNDP answers with
    big-endian TLV records, a Roomba with a JSON object whose `hostname` carries
    one of the two prefixes above. A parser that assumes everything arriving on
    5678 is its own protocol will report somebody's router as a robot.

!!! note "On mDNS, go by the name and not the type"
    Home Assistant
    [finds robots](https://github.com/home-assistant/core/blob/dev/homeassistant/components/roomba/manifest.json)
    under `_amzn-alexa._tcp`, by a name that starts with `iRobot-` or `Roomba-`.
    The type is named after Amazon's Alexa, not after iRobot, so it proves
    nothing by itself, and the spec declares no `mdns` discovery method for it.
    An earlier revision guessed `_amzn-wplay._tcp`, which is Amazon's
    Whisperplay (Fire TV).

Discovery needs broadcast to reach the robot, so a client-isolated guest SSID
or a VLAN that does not forward broadcast will find nothing even though the
robot is up and its broker is answering — falling back to a known IP is always
valid.

## Getting the password

There are two routes to the same pair of values. **Do this before you firewall
the robot**: the button route is local and unaffected, but the account route
needs both the phone and iRobot's API reachable.

The password is stable — community reports have it changing only on a **factory
reset**. Write it down. It is the same BLID/password pair Home Assistant,
dorita980 and every other local client will ask you for.

### Route 1: the HOME button (no account)

dorita980's `get-roomba-password <ip>`.

1. Put the robot **on its dock**, powered on, and **close the iRobot app** on
   every phone — the robot serves one client at a time.
2. **Hold HOME for about two seconds**, until the robot plays a series of
   tones, then release. The robot is now in password-disclosure mode for a
   short window.
3. Open TLS to `<robot-ip>:8883`. The certificate is self-signed — pin it on
   first sight rather than trying to validate it against a CA.
4. Write the seven-byte probe and read one reply.

| | |
|---|---|
| **Probe** | `f0 05 ef cc 3b 29 00` |
| | `0xf0` — an MQTT reserved packet type<br>`0x05` — payload length<br>`ef cc 3b 29 00` — the payload |
| **Reply** | `[0xf0][length][payload]`. Read until you have `2 + length` bytes, and use only those. A connection that closes sooner gave you an incomplete reply, not a short password. |
| **Payload** | `ef cc 3b 29` (the probe's magic, echoed), one status byte, then the password. |
| **Extraction** | Check byte 0 is `0xf0`. The password is bytes **7** to `2 + length` of the reply, decoded as ASCII and cut at the first NUL. |
| **Not in disclosure mode** | A reply **shorter than 8 bytes**. Release, re-hold HOME, retry. |
| **Model can't disclose** | Status byte `0x03`, as in `f0 05 ef cc 3b 29 03`. Use the account route; holding the button again will not help. |

!!! note "dorita980's offsets 13 and 9 are offset 7"
    roombapy slices the raw reply at 7. dorita980 appears to slice at 13, or
    at 9 when the header arrives in its own read, but it decodes the reply as
    UTF-8 first. The bytes `f0`, `ef` and `cc` are not valid UTF-8, so each
    becomes a three-byte replacement character when the string is turned
    back into a buffer: 3 + 1 + 3 + 3 + 1 + 1 + 1 = 13, and 3 + 3 + 1 + 1 + 1
    = 9. All three point at the same byte.

    An earlier revision of this page read them as three different framings
    and told clients to skip the non-printable bytes after the header
    instead. That fails on the real reply: the echoed `3b 29` is `;)`, which
    is printable, so the "password" came back with `;)` and the status byte
    on the front, and the broker refused it.

    Still not replayed against a robot here.

Keep the **whole** string. A Roomba password looks like
`:1:1486937829:gktkDoYpWaDxCfGh` — it starts with a colon and contains colons,
and clients that "helpfully" split on the first one break.

The reply also carries the BLID, but the UDP-5678 announcement's `hostname` is
the easier read.

!!! note "j-series TLS resets"
    j7-era firmware is reported to reset the TLS connection on the first
    attempt or two before answering. Retry inside the window rather than
    treating one reset as a refusal — the
    [homebridge-roomba](https://github.com/homebridge-plugins/homebridge-roomba)
    issue tracker is the best public record of the timings that get past it.

!!! warning "Legacy TLS ciphers"
    Older firmware negotiates only `AES128-SHA256`
    (`TLS_RSA_WITH_AES_128_CBC_SHA256`) and expects legacy renegotiation.
    Runtimes whose TLS stack has retired that suite — anything on BoringSSL,
    which includes Dart and Chromium — **cannot complete the handshake at
    all**, and fail before the probe is written. dorita980 works around it with
    the `ROBOT_CIPHERS` and `ROBOT_TLS_LEGACY` environment variables. A client
    that cannot select ciphers should say so plainly rather than reporting the
    robot as unreachable.

### Route 2: the iRobot account (credential extraction only)

[`python scripts/router_setup.py irobot`](../router-setup.md#roombas-ask-your-irobot-account)
does this for every robot on the account, and so does dorita980's
`get-roomba-password-cloud <email> <password>`. Use it when the button handshake
will not complete. It returns the **same** BLID and password the local route would
have — nothing about steady-state control needs an account.

1. `GET https://disc-prod.iot.irobotapi.com/v1/discover/endpoints?country_code=US`
   for the Gigya API key (`gigya.api_key`), the Gigya data-centre
   domain (`gigya.datacenter_domain`, a bare domain such as `us1.gigya.com`)
   and the iRobot API base, which sits at
   `deployments[current_deployment].httpBase` — there is no top-level
   `httpBase`. Every country we asked for got the same reply (2026-12-27), and one
   that iRobot doesn't serve gets no `gigya`, so always send `US`.
2. `POST https://accounts.<datacenter_domain>/accounts.login` with the account
   email and password →
   `UID`, `UIDSignature`, `signatureTimestamp`.
3. `POST {httpBase}/v2/login` with that assertion and the client's `app_id` →
   a **`robots`** map **keyed by BLID**, each entry carrying `password`,
   `name`, `sku` and `softwareVer`. It has no address and no MAC, so finding the
   robot on your network is a separate step.

Gigya refuses with a status of 200 and an `errorCode`: 403042 for a wrong email or
password, 403041 or 403120 for an account that is disabled, or locked after too
many tries. A lock clears by itself, so wait about ten minutes: another try can
extend it. The iRobot API can also refuse with a 200, an `errorMessage` and no
`robots`. If that message is about an MQTT slot, close the iRobot app or try again
later.

Treat the account password as write-never: use it for the one login call and
keep nothing. Store `password` against `blid`, discard the Gigya assertion.

## The local MQTT session

| | |
|---|---|
| **Transport** | MQTT 3.1.1 over TLS, TCP **8883**, on the robot |
| **Certificate** | Self-signed. Pin it; do not expect a CA chain. |
| **Client ID** | The BLID |
| **Username** | The BLID |
| **Password** | The extracted per-robot secret |
| **Ciphers** | `AES128-SHA256` on older firmware; newer firmware negotiates TLS 1.3 suites |

Subscribe to `#` after connecting and treat every message as state, which is
what roombapy does (dorita980 reads every payload without looking at its
topic). That saves guessing which topic a given firmware publishes on.

## Commands

Publish to the **`cmd`** topic. The payload is a JSON envelope:

```json
{"command":"clean","time":1755129600,"initiator":"localApp"}
```

`time` is Unix epoch seconds from **the sender's** clock at the moment of
sending — that is how every published client fills it. What the robot does with
the value is undocumented and untested here, so send a real timestamp rather
than a constant. `initiator` is `localApp` for a LAN client.

| `command` | Meaning |
|---|---|
| `clean` | Start or resume a full cleaning mission. `start` is accepted as a synonym. |
| `pause` | Pause the mission; the robot stays where it is. |
| `stop` | End the mission. The robot stops and **stays put** — it does not go home. |
| `resume` | Resume a paused mission. |
| `dock` | Return to the dock. **Only accepted from a paused or stopped state**, which is why a single "send home" button sends `stop` then `dock`. |
| `find` | Beep so you can find the robot under the sofa. Silent while docked. |

## State

The robot pushes state as `{"state":{"reported":{...}}}` documents, reported to
include an `$aws/things/<blid>/shadow/update` topic. Each push is partial, so
merge it into what you already hold. **`delta` is not a state feed**: it is the
topic a client *publishes* settings to, as `{"state":{...}}` (dorita980's
`setPreferences`). The fields worth binding:

| Path under `state.reported` | Type | Meaning |
|---|---|---|
| `batPct` | integer % | Battery charge |
| `cleanMissionStatus.phase` | string | `charge`, `run`, `stop`, `hmUsrDock` (going home on request), `hmMidMsn` (going home to recharge), `hmPostMsn` (going home, mission done), `evac`, `stuck`, `chargingerror` (docked but not charging) |
| `cleanMissionStatus.cycle` | string | `none`, `clean`, `spot`, `evac`, `dock` |
| `bin.full` | boolean | Bin needs emptying |
| `bin.present` | boolean | False when the bin has been removed |
| `name` / `sku` / `softwareVer` | string | Identity, model, firmware |

Newer firmware in this generation **stops reporting the robot's x/y `pose`**.
Bind mission phase, not position.

## Keep it off the internet

The single biggest risk to everything on this page is an over-the-air firmware
update that removes the local broker — which is exactly what happened to the
2025 models. dorita980's README has said so for years: block the robot's
internet access.

What you lose by blocking it: remote (off-LAN) control from the vendor app,
cloud-side scheduling, map sync on the mapping models, and OTA updates. What
keeps working: everything in this document.

Block the robot itself, not a list of names. The hosts in the spec's
`cloud.hosts` belong to the account route to the password, so blocking them
breaks that route and leaves the robot online. Nobody has published the name the
robot connects to.

[Router Setup](../router-setup.md) finds the robot and writes the rule for
OpenWrt and MikroTik. For UniFi and the other common home platforms there are
steps at [liberatedbread.com/firewall/](https://liberatedbread.com/firewall/).

**Order matters**: get the password *first*. The account route stops working the
moment the robot or the phone is cut off. Reading it off the robot itself, with
the HOME button, is local and still works afterwards.

## Setup and reset

**Initial provisioning** (getting a factory-fresh robot onto Wi-Fi) is a vendor
app job and is not documented outside iRobot. What a third-party client needs
is the credential extraction above, which applies to an already-provisioned
robot.

**Factory reset** clears the Wi-Fi credentials and the cloud registration, and
— importantly — **mints a new local password**. A robot reset since you wrote
its password down will refuse the old one. Maps and mission history are lost on
the models that keep them.

- **600/800/900 series**: hold `DOCK` + `SPOT Clean` + `CLEAN` together until
  the robot signals the reset, then release.
- **i/j/s series**: hold `HOME` + `SPOT Clean` + `CLEAN` together until the
  ring swirls clockwise, then release.

!!! warning "Holding CLEAN alone is a reboot, not a reset"
    It restarts the robot and changes nothing else. That distinction matters
    more here than it usually would: this page tells you a reset mints a new
    password, so someone who reboots believing they reset will either wait for
    a credential change that never comes, or decide their saved password is
    dead and redo the whole handshake for nothing. Both procedures above are
    multi-button holds for exactly that reason.

**Rebinding to a new router** does not need a factory reset. A provisioned
robot can be put back into Wi-Fi setup mode and pointed at the new network —
vendor-documented and widely reported, though not replayed here, so treat it as
low confidence and be ready to fall back to a reset.

The useful consequence: **if the move doesn't reset the robot, the password
survives it.** A credential you saved before changing routers keeps working —
which is why anything storing one should key it on the BLID rather than on the
address the robot happened to have.

## References

- [koalazak/dorita980](https://github.com/koalazak/dorita980) — the reference
  implementation and the origin of everything here (MIT)
- [koalazak/rest980](https://github.com/koalazak/rest980) — REST interface over
  dorita980, the easiest way to exercise the protocol by hand
- [pschmitt/roombapy](https://github.com/pschmitt/roombapy) — the Python
  implementation; backs Home Assistant's `roomba` integration
- [Home Assistant — Roomba integration](https://www.home-assistant.io/integrations/roomba/)
  (`iot_class: local_polling`)
- [NickWaterton/Roomba980-Python](https://github.com/NickWaterton/Roomba980-Python)
  — an independent reading of the same password handshake
- [homebridge-plugins/homebridge-roomba](https://github.com/homebridge-plugins/homebridge-roomba)
  — where the j-series TLS-reset behaviour is recorded

## Contributors

- Protocol: [@koalazak](https://github.com/koalazak) (dorita980),
  [@pschmitt](https://github.com/pschmitt) (roombapy) and the contributors to
  both — all of the reverse engineering
- This transcription: Liberated Bread

Machine-readable spec: `device-specs/devices/irobot-roomba.yaml`
