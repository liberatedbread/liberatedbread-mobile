# Samsung legacy Wi-Fi air conditioners (Smart Air Conditioner / Smart Home era)

> **Status**: Identify-only documentary spec (untested; needs a TLS 1.0 mutual-TLS handler)
> **Protocol**: WiFi (TLS 1.0 line-XML on TCP 2878; HTTPS REST on TCP 8888 for the later generation)
> **Manufacturer**: Samsung Electronics
> **Manufacturer Status**: Shutdown. Samsung's Smart Appliance service, these units' cloud, ended on 1 December 2026.

## Overview

Samsung sold Wi-Fi room air conditioners, mostly wall-mounted splits, from
about 2011. These units predate SmartThings. They were set up with the
**Smart Air Conditioner** app (`com.samsung.rac`), or for the later units
with **Samsung Smart Home**, and they reached the outside world through
Samsung's **Smart Appliance** service. Samsung's notice at
[samsungsmartappliance.com](https://www.samsungsmartappliance.com/index-en.html)
says every Smart Appliance service ended on **1 December 2026**, and that
account and device data are deleted. An owner's report in
[atxbyea/samsungrac#145](https://github.com/atxbyea/samsungrac/issues/145)
(opened 2026-12-08) quotes the notice.

The units never needed that service on the LAN. Open-source clients speak
their local protocols directly, and there are three of those. A client has to
work out which one a unit speaks before it sends anything:

| Generation | Years (approx.) | Port | How to recognise it |
|------------|-----------------|------|---------------------|
| **A0 — DRC** | 2011–2012 | TCP 2878, TLS | First line after the handshake is `DRC-1.00` |
| **A — DPLUG / AC14K** | 2013–2015 (AR\*\*HSFS\*, AR\*\*FSSS\*, SWL-B70F module) | TCP 2878, TLS | First line contains `DPLUG-1.` (1.6 seen) |
| **B — REST** | 2016–2018 (e.g. AR12MSPXBWKNEU) | TCP 8888, HTTPS | nginx 400 without a client certificate; `GET /devices` returns `type: Air_Conditioner` |

Generations A and A0 share everything except the greeting. Generation B is a
different protocol on a different port. The spec's structured commands cover
generation A. Generation B's requests are in
`protocol_details.samsung_rest_8888` and `http_endpoints`, because a spec's
command block can only address one port.

**After the shutdown.** From 2026-12-07 owners report that some units leave
and rejoin Wi-Fi about every 30 seconds. The module runs a periodic
connectivity check against the retired service, and when the check fails it
drops off Wi-Fi. That takes the unit off the LAN too. There are two
workarounds:

1. **Block the unit's Internet access** at the router while keeping LAN
   traffic, including TCP 2878, DHCP and DNS. This fixed it for the owner in
   issue #145.
2. **Answer the check locally.** Resolve the check's host name
   (`s1.samsungsmartappliance.com` or
   `device-auth.samsungsmartappliance.com`, depending on model and firmware)
   to a LAN web server. That server answers
   `GET /OpenAPI/service/cerm/device/test` on port 80 with `200 OK`, content
   type `binary/octet-stream` and the 13-byte body `Test Success` followed by
   a line feed. See samsung_ac_dplug's
   [legacy-connectivity guide](https://github.com/porech/samsung_ac_dplug/blob/main/docs/legacy-connectivity.md).

## Hardware

| Property | Value |
|----------|-------|
| Models | AR09/12HSFS\*, AR09/24FSSS\* (generation A); AR12MSPXBWKNEU and similar (generation B); earlier DRC units not identified by model |
| Wi-Fi module | SWL-B family (SWL-B70F named), 2.4 GHz |
| MAC prefixes | `F8:04:2E`, `F4:7B:5E`, `84:25:DB`, `5C:F6:DC`: Samsung's general blocks, as used by samsung_ac_dplug's DHCP matcher; low confidence on their own |
| DUID | The Wi-Fi MAC in upper-case hex, no separators (`00:00:5E:00:53:01` → `00005E005301`) |
| Category | `climate` |
| Companion apps | Smart Air Conditioner (`com.samsung.rac`) and Samsung Smart Home. Both historical. |

## Security note

Read this before connecting one of these to anything.

- **TLS 1.0 only, with SHA-1 CBC suites.** Clients have to drop OpenSSL to
  `@SECLEVEL=0` (`HIGH:!DH:!aNULL:@SECLEVEL=0`, which settles on
  `AES256-SHA`). The connection gives you no meaningful transport security.
- **Everybody shares one client certificate.** The units demand a client
  certificate (CN `AC14K_M`, chained to Samsung's `RemoteAccessCA(CE)` /
  `CECA` / `ROOTCA`, valid 1960–2060), and it is the same one for every unit
  and every app install. Its private key was pulled out of the vendor app,
  and every open-source client listed below ships it. It proves nothing about
  who is connecting. This page and the spec describe it and do not
  reproduce it.
- **The unit's certificate is self-signed**, and no client verifies it.
- **The token is the real gate.** A unit hands one out only when someone
  switches it on at the unit within about 30 seconds of the request.
- **AP-mode provisioning needs no token.** The `SMARTAIRCON` setup network
  uses a fixed passphrase that is the same on every unit. While a unit is in
  AP mode, anyone in radio range can point it at another network.

Keep these units on an isolated segment with no Internet access, which the
shutdown workaround already recommends.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Wi-Fi only for a new or re-provisioned unit. Every unit needs a token, taken once. |
| Methods | `wps` (remote gesture) then `button_pairing` (token by power-on); alternative `softap_http`-typed AP provisioning (really a TLS line protocol) |
| Setup AP | `SMARTAIRCON`, passphrase `1111122222`, with the unit at a fixed gateway address (given in the spec's `softap.gateway_ip`) |
| Passphrase protection | `tls`: sent in clear inside the TLS 1.0 session |
| Confidence | medium (one library author verified the flows on three units; this project has not) |

**Wi-Fi by WPS (generation A, primary).** Make sure the unit is not in AP
mode. Hold **Settings** on the remote for about 4 s. This is a hidden
function, and the display only blinks. Then press WPS on the router within
about two minutes. The Wi-Fi LED goes solid when the unit has joined.

**Wi-Fi by the setup AP (generation A, no WPS).** Hold **Timer** on the
remote for about 4 s, and the unit hosts `SMARTAIRCON`. Join it. Open TLS to
the unit on 2878 and read the greeting and the `InvalidateAccount` line. Then
send one line, with no authentication:

```xml
<Request Type="APConnectionConfig"><ConnectionConfig SSID="ExampleNet" AuthMode="WPA2" EncryptType="AES" Key1="correct horse"/></Request>
```

`OPEN` takes neither `EncryptType` nor `Key1`, `WEP` takes `Key1` only,
`WPA` goes with `TKIP`, and `WPA2` with `AES`. On `Status="Okay"` the unit
leaves the AP and joins. In AP mode the unit ignores everything else,
including `GetToken`.

**Token (generation A).** Switch the unit **off**. Connect, wait for
`InvalidateAccount`, and send `<Request Type="GetToken" />`. The unit answers
`Status="Ready"`. Switch the unit **on** with its remote within about 30 s,
and it sends `<Update Type="GetToken" Status="Completed" Token="…"/>`.
`ErrorCode="301"` means the window was missed. Store the token per DUID. It
survives reboots, and a Wi-Fi module reset is reported to invalidate it.

**Token (generation B).** Run an HTTPS listener on the client's TCP **8889**
that presents the same `AC14K_M` certificate. Switch the unit off. `POST
https://<unit>:8888/devicetoken/request` with the client certificate,
`Content-Type: application/json` and a `DeviceToken` header with any value.
Switch the unit on within about 30 s, and it POSTs `{"DeviceToken": "…"}`
to `/devicetoken/response` on your listener.

### Factory reset

No source documents a full Wi-Fi module reset. Holding **Timer** for 4 s
toggles AP mode, which is enough to re-provision. Whether it also clears
tokens is unknown, so the spec records the reset as `applicable: unknown`.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: a token, issued by the unit |
| Security mode | `app_layer` |
| Window | about 30 s after the token request |
| Proof of access | Switching the unit on (from off) with its remote |
| Connections | One TLS client at a time. Stop other clients before taking a token. |

## Protocol Summary

### Discovery

- **DHCP + probe (recommended).** Match the router's DHCP lease on one of
  the OUIs above, then open TLS to 2878 and read the first line. This is
  what samsung_ac_dplug does.
- **SSDP-style announcement (weak).** The 2014 Node client sends a `NOTIFY *
  HTTP/1.1` to the subnet broadcast on UDP 1900 with `SERVER: AIR
  CONDITIONER`, `SPEC_VER: MSpec-1.00`, `SERVICE_NAME: ControlServer-MLib`
  and `MESSAGE_TYPE: CONTROLLER_START`. It reads the `MAC_ADDR` header of
  each reply as the DUID. The 2026 library found that the units did not
  answer reliably, and the exact bytes are this spec's reading of the older
  client, not a capture.
- **Generation B** has no documented discovery. Probe TCP 8888.

### Generation A framing (TCP 2878)

After the TLS handshake, every message is **one line of UTF-8 XML ended by
CR LF**. Clients send no XML prologue. Units sometimes prefix their lines
with one, so strip it. A session runs:

```
→ DPLUG-1.6                                   (or DRC-1.00)
→ <Update Type="InvalidateAccount"/>
← <Request Type="AuthToken"><User Token="11111111-2222-4333-8444-555555555555"/></Request>
→ <Response Type="AuthToken" Status="Okay" StartFrom="2026-12-27/09:30:00"/>
← <Request Type="DeviceState" DUID="00005E005301"></Request>
→ <Response Type="DeviceState" Status="Okay"><DeviceState><Device DUID="00005E005301" …><Attr ID="AC_FUN_POWER" Type="RW" Value="On"/>…</Device></DeviceState></Response>
← <Request Type="DeviceControl"><Control CommandID="cmd" DUID="00005E005301"><Attr ID="AC_FUN_TEMPSET" Value="24" /></Control></Request>
→ <Response Type="DeviceControl" Status="Okay"/>
→ <Update Type="Status"><Status><Attr ID="AC_FUN_TEMPSET" Value="24"/></Status></Update>
```

`→` is unit to client, `←` client to unit. The values are invented.
`StartFrom` is the unit's clock in UTC. A missing or wrong DUID gets
`ErrorCode="103"`. An `Okay` to a `DeviceControl` means the unit accepted the
command, not that it has applied it. Confirm with the `Update` push or a
fresh `DeviceState`.

### Core attributes

| Attribute | Access | Values |
|-----------|--------|--------|
| `AC_FUN_POWER` | RW | `On`, `Off` |
| `AC_FUN_OPMODE` | RW | `Auto`, `Cool`, `Dry`, `Wind` (fan only), `Heat`. Setting it does not power the unit on, so send `AC_FUN_POWER On` first. |
| `AC_FUN_TEMPSET` | RW | Whole degrees, 16–30 °C (60–86 °F on Fahrenheit units) |
| `AC_FUN_TEMPNOW` | R | Room temperature, whole degrees |
| `AC_FUN_WINDLEVEL` | RW | `Auto`, `Low`, `Mid`, `High`, `Turbo` |
| `AC_FUN_DIRECTION` | RW | `Fixed`, `SwingUD`, `SwingLR`, `Rotation`, plus vane positions (`Indirect`, `Direct`, `Center`, `Wide`, `Left`, `Right`, `Long`) |
| `AC_FUN_COMODE` | RW | `Off`, `Quiet`, `Sleep`, `Smart`, `SoftCool`, `TurboMode`, `DlightCool`, `WindMode1`–`3` |
| `AC_ADD2_OPTIONCODE` | R | Capability bitmask, below |

Units report attributes for features they don't have, so gate features on
**`AC_ADD2_OPTIONCODE`**. A feature is present when `(code & mask) == mask`.
The masks: 2 SPi purifier, 4 Fahrenheit, 8 Turbo/SoftCool, 32 Quiet,
**64 cool-only (heat is available only when this bit is clear)**, 128 Color
of Wind, 1024 horizontal louver, 2048 humidity sensor, 16384 power logging,
32768 inverter. For example, `32936` = inverter + Color of Wind + Quiet +
Turbo, with heat available and no horizontal swing.

### Generation B (HTTPS 8888)

All requests carry the client certificate, `Content-Type: application/json`
and `Authorization: Bearer <token>`.

| Request | Body | Values |
|---------|------|--------|
| `GET /devices` | — | `Devices[0].Operation.power`, `.Mode.modes[0]`, `.Temperatures[0].current/desired/unit`, `.Wind.speedLevel/direction` |
| `PUT /devices/0` | `{"Operation": {"power": "On"}}` | `On`, `Off` |
| `PUT /devices/0/mode` | `{"modes": ["Cool"]}` | `Auto`, `Cool`, `Dry`, `Wind`, `Heat` |
| `PUT /devices/0/temperatures/0` | `{"desired": 24}` | integer, in `unit` |
| `PUT /devices/0/wind` | `{"speedLevel": 2}` | 0 auto, 1 low, 2 medium, 3 high, 4 turbo |
| `PUT /devices/0/wind` | `{"direction": "Up_And_Low"}` | `Fix`, `Up_And_Low`, `Left_And_Right`, `All` |
| `PUT /devices/0/mode` | `{"options": ["Comode_Quiet"]}` | `Comode_*`, `Spi_On/Off`, `Autoclean_On/Off`, `Volume_Mute/100`, `Sleep_<h>` |

## Tools Used

None run against hardware for this spec. Facts come from the open-source
clients and threads below.

## References

- [porech/pysamsung-dplug](https://github.com/porech/pysamsung-dplug): the
  protocol library and the most complete write-up of generation A (MIT).
- [porech/samsung_ac_dplug](https://github.com/porech/samsung_ac_dplug):
  Home Assistant integration with DHCP discovery and guided token setup.
- [atxbyea/samsungrac](https://github.com/atxbyea/samsungrac): the
  climate_ip integration with configurations for both 2878 and 8888.
- [CloCkWeRX/node-samsung-airconditioner](https://github.com/CloCkWeRX/node-samsung-airconditioner):
  the 2014 client for the DRC-1.00 units.
- [cicciovo/homebridge-samsung-airconditioner](https://github.com/cicciovo/homebridge-samsung-airconditioner)
  and the openHAB thread
  [NewGen Samsung AC Protocol](https://community.openhab.org/t/newgen-samsung-ac-protocol/33805):
  the port-8888 API.
- [Samsung Smart Appliance end-of-service notice](https://www.samsungsmartappliance.com/index-en.html).

## Contributors

- Spec written from public sources, 2026-12-27.
