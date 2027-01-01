# Fitbit Aria FB201 — protocol v3 replacement server

> **Status**: Spec available; capture-validated, untested on hardware here
> **Protocol**: Scale-initiated cleartext HTTP on TCP 80, protocol v3
> **Manufacturer**: Fitbit
> **Integration**: Identify-only; an owner-run DNS override and replacement server are required

## Scope and what can be rescued

This guide covers only the **original Fitbit Aria FB201/FB201B/FB201W,
firmware v37, protocol v3**. It does not cover Aria 2 FB202, whose compatibility
must not be inferred, or Aria Air FB203, which has a
[separate BLE protocol](fitbit-aria-air-fb203.md).

The original Aria has **no scale-hosted phone/LAN API**. It resolves the
hard-coded `www.fitbit.com`, connects to that name over plain HTTP TCP 80 and
uploads to the server. A local implementation therefore has two required parts:

1. a DNS override, scoped only to the owner's scale, that resolves
   `www.fitbit.com` to a trusted LAN server; and
2. a bounded replacement server implementing the register, validate and upload
   exchange below.

This project's mobile consumer does not provide that DNS/server role, so the
spec is `identify_only`. It does not offer generic mobile weight controls.
Community projects such as helvetic demonstrate the replacement-server model;
aria2mqtt instead relays onward and is not, by itself, a durable cloud-free
receiver.

## Hardware and manual

| Property | Value |
|----------|-------|
| Models | Original Aria FB201, FB201B and FB201W only |
| Capture profile | Firmware 37, protocol 3 |
| Radio | Wi-Fi; vendor manual requires an 802.11b-compatible network and DHCP |
| FCC ID | XRAFB201A (printed in the manual) |
| Category | `scale` / body composition |
| Manual | [Fitbit Aria Rev C user manual (vendor PDF)](https://staticcs.fitbit.com/content/assets/help/manuals/manual_aria_en_US.pdf) |

The manual documents setup and Wi-Fi re-entry, not the binary protocol. Aria 2
FB202 owners must not use this document.

Community projects report protocol v3 working on firmware 35 (helvetic) and 39
(aria-spoof). Only firmware 37 is confirmed by captures, and it is the only
version this profile accepts.

The captured unit's MAC starts `20:F8:5E` (a Delta Electronics block shared with
other products), and its DHCP hostname is `GainSpan` plus the last three MAC
bytes in lowercase hex. GainSpan is the Wi-Fi module's vendor, so neither signal
identifies an Aria.

## Security boundary

There is no TLS and no server authentication. During the community-reported
SoftAP setup, the home SSID, Wi-Fi passphrase and account-link token travel over
an open wireless network and cleartext HTTP. Runtime uploads expose the scale
MAC, static 16-byte `auth_code`, settings and health measurements. Anyone who
can capture an upload can copy that static `auth_code`.

Use a trusted, segmented LAN and a scale-only DNS rule. Never expose the
replacement listener to the internet or public Wi-Fi, and do not log real
passphrases, tokens, auth codes, addresses, user records or weight data. The
examples and tests in the spec use only a documentation-range MAC and invented
values.

## Receiver exchange

All paths below are on the **replacement server**, not on the scale.

| Order | Request | Required success response |
|-------|---------|---------------------------|
| 1 | `GET /scale/register?serialNumber=<12-uppercase-MAC-hex>&token=<token>&ssid=<ssid>` | HTTP 200, empty body |
| 2 | `GET /scale/validate?serialNumber=<12-uppercase-MAC-hex>&token=<token>` | HTTP 200, one-byte body `T`; chunked in the captures |
| 3 | `POST /scale/upload` with raw binary body and historical `application/x-www-form-urlencoded` MIME type | HTTP 200 with exact `Content-Length` and the binary response below |

Despite its MIME type, the upload body is not a form or base64 document. Keep
it as raw bytes. A receiver should validate body bounds and checksum before
using the MAC, auth code or any measurement.

## Upload request

Every multi-byte integer, including the CRC, is little-endian. An empty upload
is exactly **48 bytes**:

| Offset | Size | Field |
|--------|------|-------|
| 0 | 4 | `protocol_version = 3` |
| 4 | 4 | Battery percent (the observed range is not a validity rule) |
| 8 | 6 | Raw scale MAC bytes |
| 14 | 16 | Static per-scale `auth_code` |
| 30 | 4 | `firmware_version = 37` |
| 34 | 4 | Unknown field, value 33 in all 20 captures |
| 38 | 4 | Device Unix clock, potentially stale |
| 42 | 4 | `measurement_count = 0` in every capture |
| 46 | 2 | CRC-16/XMODEM over bytes 0–45 |

With records, total length is `48 + 32 × measurement_count`; the final two
bytes are the CRC over every preceding byte. Require that exact length before
allocating or parsing records.

**Capture boundary:** all 20 requests have zero measurements. The 32-byte record
layout is community-only, from helvetic and aria2mqtt:

```text
id2:u32 = 2 | impedance_raw:u32 | weight_g:u32 | timestamp:u32 |
user_id:u32 | fat1_raw:u32 | covariance_raw:u32 | fat2_raw:u32
```

Community code interprets weight as grams (divide by 1000 for kilograms). No
nonzero record was observed in the captures, so record ordering, impedance and
fat-field scaling, and guest behavior are not independently confirmed here.

helvetic reports the newest record first, then up to 16 others oldest first.
Use each record's timestamp rather than its position, and do not enforce 16 as
a limit. Readings that could not be uploaded are reported to be kept and sent
with a later upload, so one upload can carry old readings from several people.

## Checksum and response

Use **CRC-16/XMODEM**: polynomial `0x1021`, initial value `0x0000`, no input or
output reflection, final XOR zero. Do not substitute CCITT-FALSE (initial value
`0xffff`). The standard ASCII `123456789` check value is `0x31c3`. All 20
requests and all 20 responses in the research set validate with XMODEM.

A one-user response is exactly **104 bytes**:

| Offset | Size | Field |
|--------|------|-------|
| 0 | 4 | `server_time`: current Unix seconds |
| 4 | 1 | Units: 2 (kg) observed; 0=lb and 1=stone are community-reported |
| 5 | 1 | Status `0x32` (configured); `0x64` is community-reported unconfigured |
| 6 | 1 | Flag 1; semantics unknown |
| 7 | 4 | Little-endian `user_count = 1` in every capture |
| 11 | 81 × count | Fixed-width user records |
| 92 for count=1 | 8 | Eight zero bytes |
| 100 for count=1 | 2 | XMODEM CRC over all preceding bytes |
| 102 for count=1 | 2 | Final `66 00` |

The general captured-layout length formula is `23 + 81 × user_count`, with the
eight reserved zeros and CRC immediately after the user records and a u16 LE
trailer last. That trailer is `0x19 + 0x4d × user_count` in helvetic, so `66 00`
is the one-user value (the only one captured) and zero users would end `19 00`;
require `66 00` strictly only when `user_count = 1`. Zero or multiple users follow that grammar but were not captured; no
maximum count is invented. Require the declared count to match the actual body
length exactly.

`server_time` is load-bearing: the captured scale clock was stale, and the
server response corrects it and subsequent measurement timestamps. Return the
replacement server's current correct Unix time, not the upload's stale device
clock or an arbitrary constant.

Each 81-byte user record contains user ID, 16 zero bytes, a fixed 20-byte name,
weight-tolerance window, age, a raw unmapped gender code, height, previous
weight/body-fat/covariance fields, timestamp and a zero trailing field. Exact
offsets, units and scaling are in the YAML. Preserve health data as private;
the spec's Example User is invented.

**No response-tail variant is specified.** Older community models describe a
longer update-available tail and other final values. They were not present in
these v37 captures. Do not silently accept or emit those variants as this
profile. Update-field offsets, firmware URLs, images and recovery remain
unknown; do not synthesize an update offer.

## Initial setup and Wi-Fi rejoin

The 20 captures begin after Wi-Fi onboarding. The following SoftAP request is
therefore **community-reported**, while the physical setup/rejoin behavior is
also described by the vendor manual:

1. Prepare the scoped DNS override and replacement receiver.
2. Remove and reinsert one battery. If the scale shows the previous SSID and
   “Tap to change” instead of “Set Up Active”, press briefly and firmly on the
   two corners farthest from the display.
3. Join the open `Aria XXXXXX` setup network, where the suffix is six uppercase
   hexadecimal digits derived from the scale MAC. No fixed gateway address is
   asserted.
4. Send `GET /scale/setup` with `ssid` and `custom_password` query parameters
   and the locally chosen account-link value in the `token` cookie. Use normal
   URL/cookie encoding and do not log secrets.
5. The scale joins the home network and initiates register, validate and upload
   through the DNS-selected receiver.

The vendor's own onboarding is reported to start at
`https://www.fitbit.com/scale/setup/start` and redirect to
`http://1.scale.www.fitbit.com/scale/setup`, a name the scale intercepts on its
setup network so that it receives the account `token` cookie. The local request
above supplies that cookie directly.

The setup AP is open and the request is cleartext. This flow was not replayed by
this project.

**Factory reset:** unknown. The battery/corner-press sequence is documented
Wi-Fi re-provisioning, not proof that user history, the auth code or all device
configuration is erased. Do not describe it as a full factory reset.

**Rejoin:** no in-place LAN credential-update API is documented. Use the
battery/corner-press setup sequence above; it does not require claiming a full
factory reset. Prepare the replacement service before retiring the old network.

## Pairing and verification

There is no Bluetooth or LAN pairing bond. The token and auth code are
cleartext application data that a replacement server may validate according to
its own policy; they are not proof of secure server identity. Removing a
server-side scale record does not erase the scale.

Research independently parsed all **20/20 requests and 20/20 responses** and
revalidated all **40/40 CRCs**. This project did not contact hardware.
`tests/test_fitbit_aria_fb201_spec.py` independently transcribes the format
with the standard library, reproduces the spec's synthetic empty and
community-reported nonzero requests, synthesizes/parses zero-, one- and two-user
responses, checks server time and exact trailers, and rejects bad CRCs, lengths,
counts and tails. These are offline implementability tests, not hardware proof.

## References

- [Fitbit Aria FB201/FB201B manual](https://staticcs.fitbit.com/content/assets/help/manuals/manual_aria_en_US.pdf)
- [helvetic protocol notes at the pinned revision](https://github.com/micolous/helvetic/blob/62a3564cb3abba15126f47e87f977635f458364c/protocol.md)
- [aria2mqtt decoder at the pinned revision](https://github.com/bigbadbob2003/aria2mqtt/blob/6f7d688c74ef811422bc4526cc0b06b4e77e0255/DataInterpreter.cs)
- Machine-readable layouts and synthetic vectors: `device-specs/devices/fitbit-aria-fb201.yaml`
