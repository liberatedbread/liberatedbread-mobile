# Withings Body Smart WBS13 and Body Comp WBS12 — local BLE

> **Status**: Spec Available (untested here; identify-only consumer integration)
> **Protocol**: BLE GATT, Withings WPP with mutual SHA-1 authentication
> **Manufacturer**: Withings
> **Manufacturer Status**: Active

## Overview

Two model profiles share a measurement protocol, but their
advertising, GATT endpoints and completion behavior are different:

| Property | Body Smart WBS13 | Body Comp WBS12 |
|----------|------------------|-----------------|
| WPP model | `0x10` | `0x12` |
| Discovery | WITH service and/or Body Smart name | FD77 service data and Body Comp name |
| GATT service | `00000020-5749-5448-0010-000000000000` | `00000000-0000-5749-5448-494e47530000` |
| WPP characteristic | `00000024-5749-5448-0010-000000000000` | `00000004-0000-5749-5448-494e47530000` |
| `SYNC_OK` | Send after a complete read; echo device requests | **Never send or echo** |
| Evidence | Author's scale, firmware 1311 | One community scale, firmware 1311/bootloader 2 |

The newer WITHINGS service is shared with other products and is not a WBS12
identity filter. Do not probe WBS13 endpoints on WBS12 or vice versa. Other
scales and watches are outside this spec; WBS06 uses its own incoming
Bluetooth Classic transport.

Once the owner has supplied an existing 32-character association key (`kl`),
stored measurements can be read locally without a cloud round trip. The
measurement session described first only reads, which is the safe default for
a second reader beside the vendor app. The protocol does more than that, and
[Writes](#writes) documents what the public work knows how to send: set the
clock, clear the store, turn Wi-Fi off, restore the key, write the user list.
A phone app can still reach and clear the scale first.

## Hardware and manuals

| Property | Value |
|----------|-------|
| Models | Body Smart WBS13 and Body Comp WBS12 only |
| Radio | BLE; scale also has separately managed Wi-Fi |
| Category | `scale` / body composition |
| Credentials | Existing 32-character `kl`, six-digit BLE pairing bond |
| Body Smart/Comp joint manual | [100-page FCC exhibit](https://fccid.co/api/files/s1/xnawbs13_usersmanual_6451828_a55b101ab1.pdf) |
| Body Smart vendor guide | [Withings-hosted PDF](https://media.withings.com/kits/guides/2023/body-smart/AW_IFU_WBS13_ALL_INT_K_.pdf) |

Both PDF links returned HTTP 200 with `application/pdf` on 2026-11-18.
Manuals explain owner setup, not WPP bytes.

## Initial setup

| Property | Value |
|----------|-------|
| Setup required | Existing association key, Bluetooth mode and model-specific pairing |
| Primary method | `ble_direct` with an already exported `kl` |
| Alternative | One-time owner-account `kl` retrieval; no per-reading cloud dependency |
| Wi-Fi credentials sent by this spec | None |
| Setup confidence | High (working public implementation); not replayed here |

Use the vendor app's Wi-Fi configuration flow to select Bluetooth/no-Wi-Fi
mode. That is the tested way; the message behind it is under
[Writes](#writes), seen working on Body+ only. An idle scale in Wi-Fi mode
need not advertise after a weigh-in, so Bluetooth mode is the documented
route. It is not a proven requirement: an independent ESP32 reader reports a
Body Smart left in Wi-Fi mode that still advertises after a weigh-in once a
passkey bond exists, and is read locally while it keeps uploading. The
integration this spec is drawn from saw nothing from an *unbonded* Wi-Fi-mode
scale and could not test a bonded one. That is one report on one scale, and
Body Comp in Wi-Fi mode is reported silent.

Supply `kl` through a secret store. It is 32 ASCII characters and is not the
factory/session secret in a probe reply or TLS private-key material. If no
export exists, the public integration can retrieve the owner's existing
association key once through their account. This does not provision a reset
scale, create a roster or generate a new association.

Three things are reported to make that lookup fail, and none of them means
the scale is missing:

- The account must sign in with an email address and a password. One that
  uses Apple, Google or an emailed code has to set a password first.
- Two-factor authentication has to be off while the key is fetched. The
  account API answers status 239 while it is on; the integration reported
  that as "no matching scale" up to v0.5.1. Turn it back on afterwards.
- A token from the public developer API does not work, and that API's
  device listing does not include the key.

Pair as follows:

- **WBS13:** hold the underside button for about three seconds and enter the
  six-digit code shown on the scale; roughly 30 seconds is reported.
- **WBS12:** briefly press the underside button and enter the six-digit code
  using a host agent capable of keyboard/display pairing. Subscribing before
  pairing can hang.

The scale can subsequently display “Setup failed” even when the host stored a
valid bond. Verify the bond and an authenticated measurement session rather
than treating that display alone as the result.

Pairing traps reported by people who built a reader:

- The Body Smart shows its code only after a host has asked to pair, and the
  exchange times out in about 30 seconds. Hold the passkey request open until
  the code has been read; answering at once sends a stale value and fails.
- A host that can only offer Just Works pairing fails within milliseconds.
- A bond is not an encrypted link. Ask for encryption on every connect. If
  the first subscribe is refused for insufficient authentication, the link
  has probably not finished encrypting; do not throw away a good bond.
- In setup mode the Body Smart answers a probe with no encryption at all, so
  a host that cannot start pairing itself is never prompted.
- Close the connection on every path, errors included. A connected scale
  stops advertising and is reported unusable for weighing until released.

**Factory reset:** the on-scale menu's Reset entry wipes setup. Use it only
when setup loss is intended; it is not a pairing repair. Preserve association
data first. Bond/`kl` restoration will be needed, and stored-record retention
is unknown. The procedure is reported from the public guide, not run here.

**Rebinding:** preserve `kl`, pair the new local host and leave other readers
disconnected. Battery loss can require re-pairing/key restoration. Reset is
not needed merely to change readers.

## Pairing versus authentication

BLE bonding and WPP authentication are separate. A stored bond or successful
GATT subscribe/write does not prove that either peer knows `kl`. A setup-mode
probe reply without a challenge is not an authenticated normal-mode session;
do not read stored measurements in that state.

The WPP message grammar is:

```text
message = 01 | command:u16be | payload_length:u16be | TLV...
TLV     = type:u16be | length:u16be | value
```

Variable strings and byte arrays inside a TLV have a one-byte length prefix.
Notifications are fragments, not message boundaries: buffer using the WPP
length, reject malformed/trailing data and handle back-to-back messages.
Command bit `0x4000` marks a device-initiated request. A multi-message list
ends with TLV type 256 and zero length.

### Mutual SHA-1 exchange

Normal mode answers PROBE with a 16-byte challenge and an advertised MAC
string. Preserve that string **exactly**, including case and separators; never
normalize it. For either side's challenge:

```text
answer = SHA1(challenge_bytes || exact_MAC_string_ASCII || kl_ASCII)
```

The client answers the scale's challenge and includes its own fresh,
independent 16-byte challenge. The response uses command 296 with:

1. object 291: one-byte length 20 followed by the raw client SHA-1 answer;
2. object 290: length-prefixed exact MAC string and length-prefixed client
   challenge.

The scale replies with its own 20-byte proof. Compare it in constant time to
the expected answer for the client challenge. If either side's proof is
missing, malformed or wrong, send no battery or stored-measurement request
and no `SYNC_OK`.

## Measurement session

After strict mutual verification:

1. **Battery:** command 261, empty payload. Object 263 is a big-endian uint16
   percentage. A failed read retains the last valid value, never zero.
2. **Connection reason:** command 273. Object 280 is big-endian uint16:
   1 button, 2 weigh-in, 3 firmware update (the last from app analysis only).
3. **Stored state:** command 271 with object 276 `{action=0, rc=0}`. Object
   277 is `{count:int16be, oldest_time:int32be, wifi_configured:int8be}`.
4. **All records:** if count is positive, repeat with `action=1` and collect
   through the NULL TLV. `action=2` empties the store; this session does not
   send it.
5. **Completion:** WBS13 sends `SYNC_OK` (277) after a successful complete
   read and echoes a device-initiated one. WBS12 does neither. Finish with
   `DISCONNECT` (272), not a settings write.

Errors use object 272 `{command:u16be, error:int32be}`. Surface busy (-2),
unsupported (-3), rejected (-4), unauthenticated (-5), authentication failed
(-6), invalid arguments (-8) and arguments not set (-9); do not blindly retry.

- **-5** answers every request made before the challenge exchange has
  finished. It means the sequence is incomplete, not that the key is wrong.
- **-6** is reported as the answer to a wrong `kl`. A separate study saw it
  during a vendor-app session without establishing why, so treat it as a
  failed authentication and stop.
- **-3** also came back for a stored-measurement request sent with no action
  object, so it covers a malformed request as well as an unknown command.

A setup-mode probe reply carries the unit's identity: vendor and product IDs,
name, a 17-character MAC string, a `secret` string, hardware version,
manufacturing ID, then bootloader, firmware and rescue versions. `secret` is
not `kl`. The MAC, manufacturing ID and secret identify the unit and must not
be logged or published.

### Stored measurements

Metadata object 278 contains:

```text
uid:u32be | valid:u8 | slot_count:u8 |
user_ids[slot_count]:u32be each | attrib:u8 | time:u32be
```

`time` is UTC Unix seconds and applies to following data. Only the first
`valid` user IDs are meaningful; later slots can contain junk. A malformed
metadata record invalidates its following values rather than attaching them
to the previous person/group.

`valid` and `slot_count` are two separate bytes. Taking the array length from
`valid` empties the array on a guest weigh-in, reads the slot count as
`attrib` and the first slot as `time`, and leaves thirteen bytes over. Only a
strict length check notices.

The junk is real. A second reader pulled the same stored Body Smart weigh-in
a day apart and got a different `uid` and different slot contents each time,
with values that look like leftover memory addresses. Never read past
`valid`, and never key on `uid`. On a one-profile scale, `attrib` 0 with one
valid ID is the profile and `attrib` 1 with none is a guest, who gets weight
only.

**The clock needs setting by someone.** The measurement session does not set
the scale's time. A Body+ is reported to count from power-on after a battery
change until something sets its clock, then to rebase what it holds. Sending
the time (see [Writes](#writes)) is what two of the three public readers do
on every connect. Without it, hold back a weigh-in whose time is implausibly
old, and expect one to come back under a corrected timestamp later.

Data object 279 is exactly eight bytes:

```text
value:int32be | type:u16be | exponent:int16be
```

Decode with decimal arithmetic as `value × 10^exponent`, preserving the raw
triple. The required synthetic example is `72345e-3 = 72.345 kg` for weight;
`215e-1 = 21.5%` for fat ratio.

Every sync returns the whole store and one weigh-in can be split across
groups. First preserve groups by **`(time, attributed_user)`**, where the
attributed user is the first nonzero valid user ID or `0` for guest/unknown.
Deduplicate measurement types **within each group**, retaining `user_ids` and
`attrib` for attribution; `uid` is not required as a stable identity key.

Across syncs, suppress already published samples by
**`(attributed_user, time, measurement type)`**. This prevents whole-store
rereads from becoming new history without collapsing different people. For
example, invented Bob at 90 kg, guest at 55 kg and Alice at 65 kg at one
timestamp all survive with their attribution. Guest/unknown `0` is distinct
from every named user at that timestamp.

| Type | Measurement | Unit |
|------|-------------|------|
| 1 | Weight | kg |
| 5 | Fat-free mass | kg |
| 6 | Fat ratio | % |
| 8 | Fat mass | kg |
| 11 | Heart rate | bpm |
| 76 | Muscle mass | kg |
| 77 | Body water mass | kg |
| 88 | Bone mass | kg |
| 170 | Visceral fat | dimensionless index |
| 226 | Basal metabolic rate | kcal (upstream spelling) |
| 227 | Metabolic age | years |

Fat ratio (type 6) is in the vendor app's list but neither public Body Smart
capture description shows it arriving; fat mass and weight do. Derive a
percentage if you want one, and label it derived.

Seven more types arrive from both models. One firmware study of Body Smart
1311 identifies them as the inputs to the scale's own calculation:

| Type | Reported meaning on Body Smart 1311 | Unit |
|------|--------------------------------------|------|
| 189 | Impedance magnitude at 6.25 kHz | ohm |
| 177 | Impedance magnitude at 50 kHz | ohm |
| 178 | Impedance magnitude at 250 kHz | ohm |
| 201 | Impedance phase at 6.25 kHz | radian after exponent −3 (raw value is milliradians) |
| 202 | Impedance phase at 50 kHz | radian after exponent −3 (raw value is milliradians) |
| 203 | Impedance phase at 250 kHz | radian after exponent −3 (raw value is milliradians) |
| 207 | Status of the composition calculation | flags |

That is one project's reading of the firmware, not a capture, and it is not
confirmed for Body Comp. The frequency of each phase comes from static
analysis of the vendor app. Keep these as raw diagnostics. The scale already
sends the results it computed from them, and Body+ uses different numbers
for the same job.

TLV 2451 is one unsigned byte giving a body position for the data object just
before it. The vendor app reads 2 as right arm, 3 left arm, 10 left leg,
11 right leg and 12 torso. Which positions these scales send is unrecorded.

Nothing the measurement session does removes a record, so every session returns
the whole store until the vendor app syncs and clears it. A phone in range
can do that before a local reader connects. Take the largest `time` as the
latest; list order is not documented.

## Writes

The repository's rule is to document what a protocol can do and flag the
hazards, not to narrow a device to its read surface. These are the writes the
public work describes. None was sent by this project. Each needs the
authenticated session first unless it says setup mode, which is a session
that began with a probe reply instead of a challenge.

| Write | Command | Payload | Seen working on | Advanced |
|-------|---------|---------|-----------------|----------|
| Finish sync (`SYNC_OK`) | 277 | empty | Body Smart, Body+. Unsent on Body Comp | No |
| Set clock | 1281 | TLV 1281: `utc:u32be`, `gmt_offset:int32be`, `dst_change_time:u32be`, `next_gmt_offset:int32be`. Reply TLV 1282: `drift:int32be` | Body Smart (ESP32 reader), Body+ | No |
| Close setup session | 275 | empty, after `SYNC_OK` | Body Smart (ESP32 reader), Body+ | No |
| Delete all weigh-ins | 271 | TLV 276 `{action=2, rc=0}` | Body+; the vendor app on Body Smart | **Yes** |
| Wi-Fi off (Bluetooth mode) | 265 | TLV 270 `enable:int8 = 0`; command 260 reads the network name first | Body+, setup mode | **Yes** |
| Restore association key | 308 | TLV 309 `account_id:u32be`, `kl` string; TLV 310 advertise-key string | Body+, setup mode; captured in the vendor app's Body Smart setup | **Yes** |
| Write user list | 269 | JSON in TLV 274 pieces, closed by an empty TLV 256, in messages of at most 200 bytes | Body+ | **Yes** |
| Read feature mask | 305 | empty; reply TLV 307 `mask:u32be` | Body+ | No (a read) |

Why the flagged ones are flagged, and how to get back:

- **Delete** erases every stored weigh-in and the vendor app will never see
  them. Read and save the store in the same session first.
- **Wi-Fi off** stops the scale's own uploads. Nothing documented here turns
  Wi-Fi back on; that goes through the vendor app's Wi-Fi configuration.
- **Restore key** replaces the key every reader must know. Anything but the
  account's own `kl` locks out the vendor app and every other reader until it
  is written back, from setup mode, with the saved values.
- **User list** replaces who the scale thinks its people are. A wrong list
  misattributes weigh-ins or drops body composition. The vendor app rewrites
  it at its next sync.

The user list on Body+ is a document a vendor endpoint issues to the scale;
whether a locally written one is accepted is untried. On Body Smart the
vendor app's setup also sends screen and feature lists, and a missing screen
list is reported to make the scale skip measurements, so the user list alone
is not a Body Smart setup.

Not documented because no layout is public: joining a Wi-Fi network, setting
display units on these scales, and the firmware transfer's data format. Body
Smart 1311 does have a Bluetooth firmware transfer (commands `0x0401` to
`0x0403`); [YourOwnWeigh](https://github.com/TomAnthony/YourOwnWeigh) is the
working implementation and the place to read about recovery. No factory-reset
message is known; the on-scale menu is the way.

## Advertising details

WBS13's WITH UUID grammar is
`000000SS-5749-5448-MMMM-<12 hex>`; `MMMM=0010` selects this model. After a
weigh-in the last twelve digits are the scale's identity MAC, the same value
the challenge returns; in setup mode they are zeros. Key on that, not on the
BLE address, which one reader reports is static-random and changes when the
scale reboots. Other model groups exist in the same grammar (0005 and 000d
Body+, 0006 Body Cardio, 0007 Body) and are not this spec.

The windows are short: about 15 seconds of setup advertising starting some
18 seconds after the button press, and roughly 55 seconds after a weigh-in
on Body Smart (about 40 on the one Body Comp). Nothing wakes the scale
remotely. A missed window costs nothing but the wait.

WBS12 uses FD77 service data. Its first big-endian uint16 has version in the
high nibble and model in the low 12 bits. Following TLV header bytes pack type
in the high nibble and length in the low nibble. Type 1 is a flags byte:
bit 0 installed, bit 1 sync requested, bit 2 wake-up. Connect for measurement
sync when installed and sync requested are both set. Type 2 setup addresses
and type 3 identity hashes must not be published.

## Verification and limits

The source is withings-local v0.5.0 at
`52cfaa1f9157972373d34ce3021dbcd481c2f907`, including its WPP codec,
authentication, measurement and device-profile code and documentation. This
project did not contact hardware or use real credentials, addresses or health
data.

`tests/test_withings_local_protocols.py` independently checks SHA-1 and
mutual-proof layouts, exact-MAC behavior, WPP bounds/fragmentation, exponent
scaling, per-user/time/type deduplication, model routing and FragFsm. Its
regression preserves Bob, guest and Alice at one timestamp and suppresses only
their identical records on a reread. Fixtures use a placeholder MAC, invented
key/challenges and invented measurements.

On 2026-12-29 the spec was compared, by reading only, with the integration's
later commits and with four other public projects. The second Body Smart
reader agrees on the framing, the SHA-1 exchange, the metadata layout and the
need for `SYNC_OK`. The points above marked as reported come from that
comparison, and the spec's `evidence.corroboration` says which project each
came from. See [Withings scales: who has worked out what](../research/withings-wpp-landscape.md)
for the whole family.

Remaining work includes more WBS12 units/firmware, a second report of Wi-Fi
mode with a bond, whether the BLE address really rotates, what a battery
change costs beyond the bond, the scale's clock under a client that never
sets it, reset retention, and whether the writes seen on Body+ behave the
same on these two models.

## References

- [withings-local protocol notes at the pinned revision](https://github.com/pierosavi/withings-local/blob/52cfaa1f9157972373d34ce3021dbcd481c2f907/docs/protocol.md)
- [withings-local WPP implementation (reads only)](https://github.com/pierosavi/withings-local/tree/52cfaa1f9157972373d34ce3021dbcd481c2f907/src/withings_wpp)
- [esphome-withings-wpp protocol reference](https://github.com/NavistAuLabs/esphome-withings-wpp/blob/4ec21409c9e522dfb007be74f877ecf4f9ee139a/components/withings_wpp/README.md), a second independent Body Smart reader (noncommercial licence)
- [YourOwnWeigh body-composition notes for Body Smart 1311](https://github.com/TomAnthony/YourOwnWeigh/blob/642296fcd59ed0270bcc24a1a249b7f7e93f17c8/firmware/wbs13/v1311/BODY_COMPOSITION.md)
- [Withings BLE protocol study: Body Smart](https://github.com/rworne/withings-ble-protocol-study/blob/dac47c32de5de0e755eb6d90fe292c830f5444f8/docs/BODY_SMART.md)
- Machine-readable profiles and vectors: `device-specs/devices/withings-body-smart-comp-ble.yaml`
- [WBS06 Classic guide](withings-body-wbs06-classic.md), a different transport
