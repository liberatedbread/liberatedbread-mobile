# Sphero Specdrums

> **Status**: Spec Available (bounded; no ring tested by this project)
> **Protocol**: Conditional standard BLE-MIDI + Sphero R2 custom GATT
> **Manufacturer**: Sphero
> **Manufacturer Status**: Active; Specdrums discontinued and MIX/Edu apps delisted

## Overview

Specdrums rings have two distinct local surfaces:

1. **Standard BLE-MIDI**, useful with ordinary music software when an
   owner-identified ring actually exposes that service.
2. **Sphero R2 custom GATT**, used by MIX for color/tap events, palettes and
   LEDs. Static analysis now identifies its service family and API-v2 envelope,
   but targeted Specdrums packet serialization and initialization are not yet
   capture-complete.

Do not send custom R2 writes to the MIDI characteristic or MIDI packets to the
R2 command characteristic. The machine-readable spec is
`device-specs/devices/sphero-specdrums.yaml`.

## Identity and app status

The MIX native discovery selector maps `SD-` to native type 14, which selects
the R2 radio layout with SpheroMini-family initialization. This is static
selector evidence, not an advertisement capture. Use `SD-` only as a candidate
name prefix, let the owner confirm the ring, and enumerate its real GATT table.

Sphero says MIX was removed from the App Store and Google Play in August 2024,
and Edu was removed from the App Store in summer 2025. Its downloadable Android
MIX APK is explicitly unmaintained. Local MIDI/custom BLE does not itself need
an app account or cloud session.

Sphero's EDU 12 Pack FAQ gives a concrete wake sequence: plug the ring into its
micro-USB charger to wake it, then unplug it before playing. The same FAQ tells
owners to update firmware in MIX or Edu before using Bluetooth MIDI, but gives
no minimum version; the bundled 4.2.470 image is not asserted to be that
prerequisite.

## Standard BLE-MIDI path

Continue only when the selected ring exposes:

| Role | UUID |
|---|---|
| MIDI service | `03b80e5a-ede8-4b33-a751-6ce34ec4c700` |
| MIDI Data I/O | `7772e5db-3868-4112-a1a9-f2669d106bf3` |

Read MIDI I/O once after connection; an empty initial value is not a MIDI
message. Then enable notifications and use a standard BLE-MIDI parser. The
standard service is shared by unrelated instruments and is not an automatic
Specdrums matcher.

This bounded read-only profile covers channel-voice messages, packet-local
running status, system real-time messages and timestamp unwrapping:

- Header bit 7 is set and reserved bit 6 is clear; header bits 5–0 hold the
  upper six timestamp bits.
- Timestamp bytes have bit 7 set and carry seven low bits. The 13-bit value is
  milliseconds in the sender's clock domain, from 0 through 8191 before
  unwrapping.
- Statuses `80`–`bf` and `e0`–`ef` have two data bytes; `c0`–`df` have one.
  MIDI data bytes have bit 7 clear.
- Running status applies only within one packet. A data message may reuse the
  previous timestamp, producing zero delta.
- Real-time statuses `f8`–`ff` carry their own timestamp and do not cancel
  running status.
- If timestampLow decreases within a packet, increment timestampHigh. Across
  packets, add 8192 until event time is nondecreasing.
- Packet size is bounded by negotiated ATT MTU minus three, not a universal
  20-byte assumption.

Reject SysEx, System Common, interleaved real-time data, reserved headers,
truncation, high-bit data and orphan running status. No ring color/tap-to-note,
channel or velocity mapping is asserted.

Synthetic examples checked by `scripts/test_sphero_specdrums_spec.py`:

```text
80 80 90 3c 64             one channel message at timestamp 0
80 80 90 3c 64 3c 00       running-status second message, same timestamp
80 80 90 3c 64 81 80 3c 5a second full message 1 ms later
```

MIDI-mode enablement, persistence, current service exposure and bonding remain
unverified. The independent historical review does not prove that every ring
is in MIDI mode after power-on.

## R2 custom GATT map

Static native role mapping, corroborated by independent R2 documentation:

| Role | UUID |
|---|---|
| Main service | `00010001-574f-4f20-5370-6865726f2121` |
| API command write + API response/notification | `00010002-574f-4f20-5370-6865726f2121` |
| Shell channel | `00010003-574f-4f20-5370-6865726f2121` |
| Connection/update service | `00020001-574f-4f20-5370-6865726f2121` |
| DFU information | `00020004-574f-4f20-5370-6865726f2121` |
| Anti-DOS / connection write | `00020005-574f-4f20-5370-6865726f2121` |

Command and response share `00010002`. These are native role assignments, not a
Specdrums service-discovery capture. Record actual properties and handles
before subscribing or writing. No shell, anti-DOS or firmware value is guessed.

### API-v2 envelope

For an untargeted packet:

```text
8d | flags | DID | CID | SEQ | payload... | CHK | d8
```

Compute `CHK = (~sum(flags, DID, CID, SEQ, payload...)) & 0xff` before escaping.
SOP, EOP and CHK itself are excluded from the sum. Then escape the body and
checksum:

| Unescaped byte | Wire bytes |
|---|---|
| `ab` | `ab 23` |
| `8d` | `ab 05` |
| `d8` | `ab 50` |

Emit outer `8d` and final `d8` directly. Public R2 vectors used to validate the
generic builder are:

```text
8d 0a 13 0d 00 d5 d8
8d 0a 13 01 20 c1 d8
```

These are untargeted R2 examples, **not Specdrums commands**. MIX marks its
Specdrums requests with target `0x11` and source `0x01`, plus target/source
metadata bits `0x10` and `0x20`. Where those values are serialized into final
bytes is unresolved. Capture a targeted `1a/1d` exchange before constructing a
complete ring write.

### API-level DID/CID map

The following are operation and payload definitions only, not executable GATT
commands:

| DID | CID | Direction | Payload |
|---|---|---|---|
| `1a` | `1c` | Host → ring | LED mask, then intensity for each selected LED in red/green/blue/white order |
| `1a` | `1d` | Host → ring | `01` enable or `00` disable color-tap notifications |
| `1a` | `1e` | Ring → host | Six bytes: R, G, B, confidence, class ID, tap intensity |
| `1a` | `44` | Host → ring | Empty palette request; response up to 48 bytes |
| `1a` | `45` | Host → ring | Enabled `[class, R, G, B]` entries, classes 0–11, disabled entries omitted |
| `1a` | `46` | Both | Request `[R, G, B, threshold]`; response `[class, confidence]` pairs, up to 24 bytes |
| `1a` | `47` | Host → ring | `00` DEFAULT or `01` MIDI stored palette; not proof of a firmware mode switch |

## Setup, pairing and rebinding

There is no Wi-Fi provisioning or account credential. Close other MIDI/vendor
clients, plug in the ring to wake it, unplug it before use and repeat service
enumeration on a new host. Recheck MIDI mode rather than assuming it persisted.

Pairing, bonding, one-central behavior and a device-side unpair procedure are
unknown. Sphero supports multiple simultaneous rings; the count is
host-dependent (its FAQ gives iPhone X with up to six Bluetooth connections as
an example), not a one-ring-only limit. BLE-MIDI recommends encryption but does
not establish this ring's bond requirements. Removing an OS Bluetooth entry
clears only that host's state.

**Factory reset:** unknown. Power cycling, loading a palette and entering an
update path are not documented factory resets.

## Firmware boundary

MIX 1.2.2 bundles `4.2.470.zip` containing `app.bin` and a 14-byte `crc.dat`.
It is not a standard Nordic secure-DFU manifest/init-packet ZIP. The app uses a
separate Nordic-labelled update bridge, but exact entry bytes, opcodes,
characteristic sequence, image codec and integrity algorithm are unresolved.
No update recipe or interrupted-update recovery claim is made.

## References

- [Official Specdrums MIX/Edu support](https://help.sphero.com/sphero-support/specdrums-edu-and-mix-apps)
- [Official EDU 12 Pack FAQ](https://help.sphero.com/sphero-support/specdrums-edu-12-pack-faq)
- [Official Specdrums FAQ](https://help.sphero.com/sphero-support/specdrums-faq)
- [Official discontinued-products page](https://help.sphero.com/sphero-support/discontinued-sphero-products?hsLang=en#specdrums)
- [Independent 2019 Specdrums MIDI review](https://musictech.com/reviews/controllers/sphero-specdrums/)
- [BLE-MIDI 1.0 specification mirror](https://www.hangar42.nl/wp-content/uploads/2017/10/BLE-MIDI-spec.pdf)
- [Independent Sphero R2D2 protocol reverse engineering](https://dev.to/astagi/reverse-engineering-sphero-r2d2-with-javascript-16ip)
