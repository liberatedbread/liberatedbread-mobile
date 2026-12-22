# Frontier Silicon / Frontier Smart FSAPI Internet Radios

> **Status**: Spec Available (untested). Built from community write-ups and open-source clients. This project has not run it against hardware.
> **Protocol**: WiFi / Ethernet (SSDP discovery, HTTP GET + XML "FSAPI"/NetRemote API)
> **Manufacturer**: Frontier Smart Technologies (formerly Frontier Silicon) modules, sold as Hama, TechniSat, Roberts, Revo, Medion, SilverCrest, Auna, Teufel, Pinell, Como Audio, Sangean, Dual, Ruark and others
> **Manufacturer Status**: Active (module maker). Several retail brands' apps and station portals have been retired.

## Overview

Many of the internet and DAB radios sold in Europe since about 2010 contain a
Frontier Silicon Wi-Fi module and run Frontier's firmware. The badge on the
front varies, but the local API is the same on all of them. Frontier's UNDOK
and OKTIV apps use that API, and so do Home Assistant's `frontier_silicon`
integration and openHAB's `fsinternetradio` binding. Any radio either of those
apps can find works with this spec.

The API is called **FSAPI** or **NetRemote**. Every request is a plain HTTP
GET, and every reply is a short XML document. Access is controlled by a
4-digit PIN, which is `1234` from the factory. No cloud is involved. Frontier's
services supply the internet-radio station directory and firmware updates,
but not control.

See `device-specs/devices/frontier-silicon-fsapi.yaml` for the full
machine-readable spec.

## Hardware

| Property | Value |
|----------|-------|
| Module | Frontier Silicon / Frontier Smart "Venice" family Wi-Fi radio modules |
| Radio | Wi-Fi 802.11b/g/n; Ethernet on some models; DAB/DAB+/FM tuners on many |
| Category | `speaker` |
| MAC OUIs (module maker) | `00:22:61`, `30:58:90` (Frontier Silicon Ltd); identify the module, not the brand |
| Aliases | UNDOK radio, OKTIV radio; Hama IR/DIR, TechniSat DIGITRADIO, Roberts Stream, Medion MD8xxxx, SilverCrest SIRD/SMRS, Teufel Radio 3sixty, Pinell Supersound, Revo SuperConnect, and more |
| Companion apps | UNDOK (primary), OKTIV, and rebranded vendor apps (several delisted) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (join the network) |
| Method | `device_ui` (on-radio network wizard, with WPS), `wired`, or `softap_http` (UNDOK app) |
| Passphrase protection | `device_encrypted` on the app route (RSA public key on the radio); not networked on the wizard route |
| Confidence | medium (owner's manual; not run here) |

The radio's own **Network wizard** runs on first power-up. You can also open
it later from *Menu > System settings > Network*. It scans for networks, and
you either enter the key with the tuning knob or use WPS. The UNDOK app's
"set up a new audio system" route has the phone join the radio's own setup
network. That exchange is not documented here.

**Factory reset**: *Menu > Main menu > System settings > Factory Reset > YES*.
It clears Wi-Fi settings, presets, the DAB list, alarms and the NetRemote PIN.

**Rebinding to a new network**: run the Network wizard again from the menu.
The old network does not need to be up.

**Standby**: most radios turn off their network in standby unless *Keep
network connected* is enabled in the network settings menu. With it off, a
client can put the radio into standby but can never wake it again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes. An application-layer PIN on every request |
| Security mode | `app_layer` |
| Bonding | `none` |
| PIN source | `fixed_default` (`1234`), changeable in *System settings > Network > NetRemote PIN Setup* |
| One central at a time | Depends on firmware (see sessions) |
| Confidence | medium |

**Sessions**: `CREATE_SESSION?pin=…` returns a session id. Later requests
append it as `&sid=`. There is only one session per radio, and a new one
purges the old. The client that held the old session then gets HTTP 404 on
every request. A request that carries the PIN on its own is accepted on
current firmware, so several clients can coexist that way. Older firmware
insists on a session. This is why Home Assistant's documentation warns that
the integration and the UNDOK app cannot share an older radio. The strategy
that survives both cases, and the one afsapi uses: send the PIN alone, and on
a 404, create a session and retry once.

**Unpairing**: nothing is stored per client. Changing the PIN locks everyone
out. A factory reset brings back `1234`.

## Protocol Summary

### Discovery

1. Send an SSDP M-SEARCH for `urn:schemas-frontier-silicon-com:undok:fsapi:1`.
   The LOCATION URL in the reply points at the radio's `/device` document.
2. GET `/device`. It needs no PIN. Its `webfsapi` element is the API base URL,
   for example `http://192.168.1.50:80/fsapi`. Use the host and port it gives.
   **Some models serve the API on port 2244 instead of 80.**
3. Read `netRemote.sys.info.radioId` for a stable identity.

The radios are also DLNA MediaRenderers, with a UPnP description on port 8080
(for example `/dd.xml`). That document names the *retail* brand as the
manufacturer, so you cannot use it to recognise the platform.

### Operations

| Operation | Form | Reply |
|-----------|------|-------|
| GET | `<base>/GET/<node>?pin=1234` | `<status>` and `<value><TYPE>v</TYPE></value>` |
| SET | `<base>/SET/<node>?pin=1234&value=v` | `<status>` only |
| LIST_GET_NEXT | `<base>/LIST_GET_NEXT/<node>/-1?pin=1234&maxItems=50` | `<item key=…>` of `<field name=…>`, then `<listend/>` |
| CREATE_SESSION | `<base>/CREATE_SESSION?pin=1234` | `<sessionId>` |
| DELETE_SESSION | `<base>/DELETE_SESSION?pin=1234&sid=…` | `<status>` |
| GET_MULTIPLE | `<base>/GET_MULTIPLE?pin=1234&node=a&node=b` | one `<fsapiResponse>` per node |
| GET_NOTIFIES | `<base>/GET_NOTIFIES?pin=1234&sid=…` | long poll; `FS_TIMEOUT` if nothing changed |

HTTP 403 means the PIN is wrong. HTTP 404 means the session is invalid or
required, or the path is unknown. Within a 200 reply, `<status>` is one of
`FS_OK`, `FS_FAIL` (value out of range), `FS_PACKET_BAD` (node is read-only),
`FS_NODE_BLOCKED` (wrong mode, or navigation not enabled),
`FS_NODE_DOES_NOT_EXIST`, `FS_TIMEOUT` or `FS_LIST_END`. The value tags are
`u8`, `u16`, `u32`, `s8`, `s16`, `s32` and `c8_array` (text).

### Core nodes

| Node | Type | Meaning |
|------|------|---------|
| `netRemote.sys.power` | u8 | 0 standby, 1 on |
| `netRemote.sys.mode` | u32 | key into `sys.caps.validModes`; `4294967295` = none |
| `netRemote.sys.caps.validModes` | list | `id` (IR, DAB, FM, MP, AUXIN, BLUETOOTH, Spotify…), `label`, `selectable` |
| `netRemote.sys.caps.volumeSteps` | u8 | number of steps including 0; max volume = this − 1 |
| `netRemote.sys.audio.volume` | u8 | 0 … volumeSteps − 1 |
| `netRemote.sys.audio.mute` | u8 | 0 / 1 |
| `netRemote.play.control` | u8 | 0 stop, 1 play, 2 pause, 3 next, 4 previous |
| `netRemote.play.status` | u8 | 0 idle, 1 buffering, 2 playing, 3 paused, 4 rebuffering, 5 error, 6 stopped, 7 error popup |
| `netRemote.play.caps` | u32 | bitmask of supported controls (pause, stop, skip next/prev, … add preset …) |
| `netRemote.play.info.name` / `.text` | c8_array | the two display lines |
| `netRemote.play.info.artist` / `.album` / `.graphicUri` | c8_array | track metadata, artwork URL |
| `netRemote.nav.state` | u8 | must be 1 before presets or browsing; reset by every mode change |
| `netRemote.nav.presets` | list | presets of the current mode, 0-based keys |
| `netRemote.nav.action.selectPreset` | u32 | recall preset by key |
| `netRemote.sys.info.friendlyName` / `.radioId` / `.version` | c8_array | name, stable id, firmware string |
| `netRemote.sys.info.radioPin` | c8_array (set) | change the PIN |

**Mode numbers are not portable.** Key 0 is Internet Radio on many models but
not all, and DAB, FM, AUX and Bluetooth move around by model and firmware. Read
`validModes` and select by `id`.

**Pacing**: these radios are slow. afsapi waits 0.3 s after a SET, and 1 s
after power, mode, navigation and preset changes.

## Tools Used

- Public sources only. No captures and no app decompilation.

## References

- [flammy/fsapi: FSAPI.md](https://github.com/flammy/fsapi/blob/master/FSAPI.md), the community write-up of the API
- [wlcrs/python-afsapi](https://github.com/wlcrs/python-afsapi) and [zhelev/python-afsapi](https://github.com/zhelev/python-afsapi), the Python client Home Assistant uses
- [MatrixEditor/fsapi-tools](https://github.com/MatrixEditor/fsapi-tools), the node catalogue and CLI
- [Home Assistant: Frontier Silicon](https://www.home-assistant.io/integrations/frontier_silicon)
- [openHAB: FS Internet Radio binding](https://www.openhab.org/addons/bindings/fsinternetradio/)
- [Roberts Stream 94i manual (PDF)](https://data.vandenborre.be/manual/ROBER/ROBERTS%20RADIO_M_NL_STREAM94IPLUSOAK.pdf)
