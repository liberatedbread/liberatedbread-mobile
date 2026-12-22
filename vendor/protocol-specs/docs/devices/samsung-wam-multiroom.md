# Samsung Wireless Audio Multiroom (WAM)

> **Status**: Spec Available (untested). Assembled from a 2017 community command list and two independent open-source clients; not replayed against hardware here.
> **Protocol**: WiFi (HTTP GET on TCP 55001, XML-in-query; push stream on the same port; SSDP + UPnP MediaRenderer)
> **Manufacturer**: Samsung
> **Manufacturer Status**: Unsupported. The line was discontinued around 2017 and the Multiroom app is no longer developed

## Overview

Samsung's pre-SmartThings multiroom audio line: the Shape M3/M5/M7 speakers,
the Wireless Audio 360 / Radiant360 R1, R1 Lite, R3, R5, R6 and R7, the WAM270
"Link Mate", and the soundbars that the same *Wireless Audio - Multiroom* app
drove. The hardware outlived its app because every unit serves an
unauthenticated control API on the LAN. Home Assistant users still run it in
2026 through the community `samsungwam` integration.

## Hardware

| Property | Value |
|----------|-------|
| Models (UPnP `modelName`) | `SPK-WAM1400/1500/3500/5500/6500/7500` (+`…01`): R1 Lite, R1, R3, R5, R6, R7. `SPK-WAM350/550/750` (+`…1`): Shape M3, M5, M7. `SPK-WAM270`: Link Mate. `HW-…`: soundbars |
| Radio | Wi-Fi, Bluetooth audio input; Ethernet on some units |
| Category | `speaker` |
| Companion apps | Wireless Audio - Multiroom (Android `com.samsung.roomspeaker3`, iOS), no longer developed; Home Assistant `samsungwam` (community) |

The research note that preceded this spec matched the R-series to three-digit
WAM numbers. pywam's model table, and the 2017 list's "R1 (WAM1500)", show the
R-series uses four digits. WAM350/550/750 are the Shape M speakers, not hubs.

## Protocol Summary

**Requests** are `GET /UIC?cmd=…` or `GET /CPM?cmd=…` on port 55001. The
`cmd` value is a percent-encoded XML fragment, for example:

```
<pwron>on</pwron><name>SetVolume</name><p type="dec" name="volume" val="12"/>
```

```
GET /UIC?cmd=%3Cpwron%3Eon%3C/pwron%3E%3Cname%3ESetVolume%3C/name%3E%3Cp%20type%3D%22dec%22%20name%3D%22volume%22%20val%3D%2212%22/%3E HTTP/1.1
```

Arguments are typed as `dec`, `str`, `cdata` (value in a CDATA section, with
`val="empty"`) or `dec_arr`. The optional `<pwron>on</pwron>` prefix wakes a
sleeping unit as part of the command. Clients send `mobileUUID`, `mobileName`
and `mobileVersion` headers, and the speaker echoes the UUID back as
`user_identifier`. No credential is involved.

**UIC vs CPM.** UIC is the speaker itself and local playback: volume, mute,
input (`SetFunc`), EQ, DLNA and USB, URL playback, grouping and identity. CPM is
the built-in streaming-service player: TuneIn presets, service selection, and
play, pause and stop for the active service. `GetFunc`'s `submode` says which
one is in charge: `cp` means CPM.

**Responses** are XML with root `<UIC>` or `<CPM>`, a `<method>` naming the
reply (often not the request: `GetVolume` and `SetVolume` both answer
`VolumeLevel`), and `<response result="ok|ng">` carrying the data or an
`errCode`.

```xml
<UIC><method>VolumeLevel</method><version>1.0</version><speakerip>192.168.1.50</speakerip>
<user_identifier>public</user_identifier><response result="ok"><volume>12</volume></response></UIC>
```

**Push, not polling.** The research note called the API poll-only, which is
wrong. A TCP connection held open on port 55001 keeps receiving HTTP responses,
back to back. They include replies to other clients' requests and unsolicited
events (`StartPlaybackEvent`, `PausePlaybackEvent`, `VolumeLevel` after a
button press, `MultispkGroup`). Split the stream on the `HTTP/1.1 NNN` status
line and read each body by Content-Length. `GetMainInfo` replies twice: an
empty `RequestDeviceInfo`, then `MainInfo` with the model, MAC and group state.

**Core commands in the spec:** `SetVolume`/`GetVolume` (0–30 on speakers;
soundbars report their range in `GetFeature`'s `stepofvolume`),
`SetMute`/`GetMute`, `SetFunc`/`GetFunc`
(`wifi`, `bt`, `aux`, `optical`, `coaxial`, `hdmi`, `hdmi1`, `hdmi2`, `usb`,
`soundshare`), UIC and CPM `SetPlaybackControl`, `SetTrickMode`
next and previous, `GetMusicInfo`/`GetRadioInfo`, and the identity reads
(`GetMainInfo`, `GetSpkName`, `GetSoftwareVersion`, CPM `GetDeviceId`).

**Grouping.** Send `SetMultispkGroup` with `type=main` to the master, naming the
group, `spknum` (the master counts) and the master's MAC, then one
`subspkip` + `subspkmacaddr` pair per member. MACs must be colon-separated. A
dash-separated MAC hung a speaker in a 2019 community test. `SetUngroup` to
the master dissolves the group. The full template and a worked example are in
`protocol_details.grouping`.

**Discovery.** SSDP `urn:samsung.com:service:MultiScreenService:1`. Samsung TVs
answer it too, so keep only replies whose LOCATION path contains `/smp_3_`, or
whose descriptor `modelName` is a known WAM model. Then send API calls to port
55001 on that host, not to the LOCATION port. pywam records 56001 for the
HW-Q90R soundbar.

**Not offered as plain commands:** `SetUrlPlayback` (the URL must be encoded
along with the rest of the fragment, and a non-audio URL freezes the speaker
until it is unplugged), EQ and TuneIn presets. Their fragments are in
`protocol_details.uic_api.other_methods`.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (network join) |
| Method | `wired` (units with Ethernet), `device_ui` (setup button + vendor app), `wps` (historical, to a WAM250 hub only) |
| Passphrase protection | unknown |
| Confidence | low |

Wi-Fi onboarding has only ever been done by the vendor app, and how it hands
over the credentials is not documented. On the R-series, holding the SPK ADD /
Wi-Fi SETUP button underneath for more than five seconds puts the speaker into
setup mode. Units keep their network across power cycles.

**Factory reset** (R-series, unverified): unplug, plug back in, then
immediately hold volume up and volume down on the speaker itself for about six
seconds. That is Samsung's July 2023 guidance as reported by SamMobile. The
reset erases the network settings and saved service logins and favourites. The
Shape and soundbar procedures are not established.

**Rebinding to a new network**: no API call is known. Re-run setup mode and the
vendor app. This is the spec's biggest gap.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One client at a time | No (every held connection receives every reply) |
| Confidence | medium |

Anything that can reach TCP 55001 controls the speaker. In 2019 the vendor
app began AES-128-encrypting its own requests. Plain requests are still
accepted by the units the open-source clients run against.

## Cloud dependency

Control needs no server. The speakers do contact streaming providers on their
own. In July 2023, failing Deezer and iHeart endpoints sent R-series and
M-series units across Europe into a boot loop until a provider-side fix.
Owners who blocked the speakers' internet access stopped the loop.

## References

- <https://github.com/bacl/WAM_API_DOC>: 2017 command list (R1, WAM1500)
- <https://github.com/Strixx76/pywam>: Python client: event stream, model table, volume scaling
- <https://github.com/Strixx76/samsungwam>: Home Assistant integration
- <https://github.com/krygal/samsung_multiroom>: independent Python client, SSDP filter
- <https://sites.google.com/view/samsungwirelessaudiomultiroom/>: community research site
- <https://www.sammobile.com/news/samsung-wireless-speakers-back-online-without-boot-looping/>: 2023 boot loop and reset

See `device-specs/devices/samsung-wam-multiroom.yaml` for the full machine-readable spec.
