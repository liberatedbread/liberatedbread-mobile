# SugarFur Light DJ / Zengge LEDnetWF

> **Status**: Spec Available (untested on SugarFur hardware)
> **Protocol**: BLE GATT
> **Manufacturer**: SugarFur LLC, using a Zengge LEDnetWF controller
> **Manufacturer Status**: Active

## Overview

SugarFur's Android app controls LED clothing locally over BLE, with no account
or cloud dependency. Power, effects and music largely use the Zengge LEDnetWF
layouts. HSV and scenes differ in ways that must remain independently
selectable:

- HSV checksum includes the whole 20-byte pre-checksum packet, and hue is
  reflected after RGB rounding/reordering/reconversion.
- Scenes use a 99-byte raw payload with 30 RGB slots, rather than the
  150-byte/48-color form captured on other LEDnetWF devices.

Every SugarFur behavior below is static app evidence. Reference captures show
related Zengge behavior only. No SugarFur controller has been driven by this
project, so command acceptance and physical colors remain unverified. An offline
recomputation of the packet vectors, checksum rule and hue cases (2026-12-21)
agreed with the app's formulas; that is still static evidence.

## Power and manual control

Per the vendor's setup and care guide, a handheld remote and a manual button
next to the battery in the zipper pocket change modes without the app. Coats
and jackets run from a 5 V USB-A power bank; never connect them to a wall outlet
or wall charger. Accessories are rechargeable with the included cable or use
AA/AAA batteries, depending on the product.

## Identity and setup

Match advertised names beginning `LEDnetWF`. The app reads no product ID, and
no SugarFur suffix is established. Other Zengge controllers share this prefix,
so confirm the intended controller before writing.

1. Connect directly and request MTU 517, accepting fallback to 23.
2. Discover `0000ffff-0000-1000-8000-00805f9b34fb`, FF01 and FF02.
3. Attempt to enable FF02 notifications. Lighting writes may remain available
   if this fails; remote settings require notifications.
4. Send the state query. If notifications work, also query and preserve the
   physical-remote mode before any change.
5. Prefer MTU 110 for scenes, MTU 27 for other commands, and MTU 25 for the
   22-byte remote reply.

| Role | UUID | Use |
|---|---|---|
| Service | `0000ffff-0000-1000-8000-00805f9b34fb` | Light control |
| Write | `0000ff01-0000-1000-8000-00805f9b34fb` | Commands |
| Notify | `0000ff02-0000-1000-8000-00805f9b34fb` | Binary remote-mode replies |

FF01 uses write-without-response when property `04` exists, otherwise
write-with-response. The app has no pairing key or BLE authentication exchange.
Controller/OS security is unknown; do not infer that pairing is unnecessary on
every unit.

## Packet envelope

Every packet begins with an 8-byte header:

| Offset | Size | Meaning |
|---:|---:|---|
| 0 | 1 | Flags: `00` sent, `04` in accepted remote replies |
| 1 | 1 | Sequence, incrementing and wrapping at `ff` |
| 2–3 | 2 | `80 00` for one complete segment |
| 4–5 | 2 | Raw command length, big-endian |
| 6 | 1 | Raw length + 1 |
| 7 | 1 | `0a` query, `0b` write, `15` accepted remote reply |
| 8… | N | Raw command, including its checksum |

`C(raw)` means sum every raw byte before the checksum and retain the low byte.
Power, effect, music, scenes and remote set use this raw checksum. HSV instead
sums packet bytes 0–19, including the header: equivalently
`C(raw) + sequence + 0xa6` modulo 256. At sequence `0x5a`, the two forms agree;
that is algebra, not proof of controller acceptance.

## Commands

### Power and state

```text
state query: 00 00 80 00 00 04 05 0a 81 8a 8b 96
on, seq 1:   00 01 80 00 00 0d 0e 0b 3b 23 00 00 00 00 00 00 00 32 00 00 90
off, seq 2:  00 02 80 00 00 0d 0e 0b 3b 24 00 00 00 00 00 00 00 32 00 00 91
```

The app has no general lighting ACK parser and ignores the state-query answer.
A successful final write chunk does not prove every chunk arrived or that the
lights changed.

### HSV color

Raw payload: `3b a1`, reflected hue, saturation 0–100, brightness 0–100,
seven zero bytes, whole-packet checksum.

```text
red:   00 00 80 00 00 0d 0e 0b 3b a1 78 64 64 00 00 00 00 00 00 00 c2
green: 00 00 80 00 00 0d 0e 0b 3b a1 3c 64 64 00 00 00 00 00 00 00 86
blue:  00 00 80 00 00 0d 0e 0b 3b a1 00 64 64 00 00 00 00 00 00 00 4a
```

Build hue in this order:

1. Convert selected HSV to RGB and round each channel to a whole number.
2. Reorder channels for the saved controller RGB order. The app supports all
   six RGB permutations.
3. Convert back to HSV to get the recovered hue.
4. Send `floor(((240 - recovered_hue) mod 360) / 2)`.

Hue 14° with S=V=100 and RGB order becomes `(255,60,0)`, recovers about
14.1176°, and emits `0x70`, not `0x71`. The reflection swaps red and blue but
leaves green unchanged. Whether it is intentional compensation or an app bug is
unknown. Skipping the RGB round trip gives a different hue byte for 46, 85 and
144 of the 360 whole-degree hues at V = 100, 50 and 10 (S = 100, RGB order).

The hue control applies brightness as V before RGB rounding, then rounds the
recovered S and V. Direct RGB color instead reorders the channels, converts to
HSV, truncates S and V, and sends `V * brightness / 100` with integer division.
Some app-driven animation steps send the supplied brightness unchanged.

### Built-in effects

Raw payload: `42`, effect ID 1–100, speed 1–100, brightness 1–100, raw
checksum. Effect names exist only in the app.

```text
effect 1, speed 50, brightness 100, seq 3:
00 03 80 00 00 05 06 0b 42 01 32 64 d9
```

### Music

Raw payload:

| Offset | Meaning |
|---:|---|
| 0 | `73` |
| 1 | `01` on, `00` off |
| 2 | `27` source (from the reference builder; other sources are observed) |
| 3 | Mode 1–16 |
| 4–6 | Color 1 RGB |
| 7–9 | Color 2 RGB |
| 10 | Sensitivity raw byte |
| 11 | Brightness raw byte |
| 12 | Raw checksum |

The app slider conversions are `int(slider*0.68+32)` for sensitivity (clamped
32–100) and `int(slider*0.64)` for brightness (clamped 0–100). Explicit wire
bytes should not be transformed a second time.

```text
mode 1, sensitivity slider 50, brightness slider 100, red and blue:
00 00 80 00 00 0d 0e 0b 73 01 27 01 ff 00 00 00 00 ff 42 40 1c
```

### Scenes

Raw payload is exactly 99 bytes, 107 with the header:

| Raw offset | Meaning |
|---:|---|
| 0 | `59` |
| 1–2 | `00 63` (fixed; length interpretation is a hypothesis) |
| 3–92 | 30 RGB triples; drop extras and pad missing entries black |
| 93–94 | `00 1e` (fixed; count interpretation is a hypothesis) |
| 95 | Animation 1–4; visual meanings unknown |
| 96 | Brightness 1–100 |
| 97 | `00`, unknown fixed field |
| 98 | Raw checksum |

The app contains 17 scene presets (IDs 1–17, "Scene 1" to "Scene 17") with 30
colors each, stored before channel reordering. Their palette inventory is
deliberately not reproduced. Do not replace this with the 150-byte reference
scene: cross-acceptance is untested.

### Physical remote access

Modes are `01` app only, `02` any remote, `03` paired remotes only. They govern
the separate 2.4 GHz remote, not BLE pairing.

```text
query, seq 6: 00 06 80 00 00 04 05 0a 2b 2c 2d 84
app only:     00 07 80 00 00 10 11 0b 2a 01 ff ff ff ff ff 00 00 00 00 00 00 00 0f 35
any remote:   00 08 80 00 00 10 11 0b 2a 02 ff ff ff ff ff 00 00 00 00 00 00 00 0f 36
paired only:  00 09 80 00 00 10 11 0b 2a 03 ff ff ff ff ff 00 00 00 00 00 00 00 0f 37
```

Changing to app-only can disable an existing handheld remote. Read and preserve
the current mode and obtain the owner's confirmation first. Acceptance of the
set command is unverified.

The expected reply is 22 bytes with cmdId `15` and mode at offset 9. Require the
complete notification and mode 1–3; stricter clients should also check opcode
`2b`, sequence and checksum. The app ignores those extra checks and does not
parse JSON remote replies. A plain-read timeout/unknown mode is Unsupported;
set verification with a different known mode or no usable reply after two
attempts is Failed.

## MTU and delivery

Packets split into plain `MTU - 3` slices; later slices have no replacement
header. At MTU 23, power/HSV/music split 20+1, remote set 20+4, and scenes split
20×5+7. Reassembly on SugarFur hardware is unverified, so negotiate a larger
MTU instead of relying on this behavior.

The app's 350 ms and 1.5 s timers start at queue insertion, with two query
attempts. Start new-client timers after the final chunk is written and track
all chunks. Each queued chunk write also has a 2 s limit: on expiry the app
counts the chunk as failed and continues with the next, so a backlog can use up
the query timer and a split packet can go out with a gap. A final-chunk success
callback alone is not proof of complete packet delivery.

## Pairing, reset and rebinding

No account or Wi-Fi provisioning is used. Close the previous central,
rediscover, and repeat the MTU/notification setup to move hosts. Controller
pairing/bonding and single-central limits are unknown.

No factory-reset procedure or firmware-update path was identified in the SugarFur
app. The stock Zengge app has a BLE updater on a separate FE00 service, but that
service has not been observed on a SugarFur controller; do not attempt an update.
Power
cycling, removing an OS bond, and physical-remote mode changes are not factory
resets.

## Open questions

- Product ID, firmware, controller generation and security enforcement.
- HSV checksum/hue behavior and physical color correctness.
- Scene acceptance and animation meanings.
- Small-MTU reassembly and remote-set/reply behavior.
- Meanings of scene `00 63`, `00 1e`, trailing `00`, and remote-set
  `ff`/`00`/`0f` fields.
- iOS protocol parity, the 2.4 GHz remote protocol, and firmware updates.

## References

- [SugarFur Light DJ on Google Play](https://play.google.com/store/apps/details?id=com.sugarfur.lightdj)
- [SugarFur on the Apple App Store](https://apps.apple.com/app/id6793190478)
- [Public LEDnetWF reference implementation](https://github.com/8none1/lednetwf_ble/tree/367bf5f1f1f09adc8d01365437129636c2c60d47)

The complete command templates and independent vectors are in
`device-specs/devices/sugarfur-lightdj.yaml` and
`tests/test_sugarfur_lightdj_spec.py`.
