# openScale-documented BLE Body Scales

> **Status**: Spec Available (unverified on hardware by this project)
> **Protocol**: BLE GATT
> **Manufacturer**: Beurer / Sanitas / SilverCrest, Medisana, Trisa
> **Manufacturer Status**: Active

## Overview

Three locally readable body-scale families documented by openScale:
Beurer/Sanitas/SilverCrest, Medisana BS430/BS440/BS444, and Trisa Body Analyze
4.0. None of the local protocols requires a vendor cloud session. The
machine-readable source is `device-specs/devices/openscale-body-scales.yaml`.

All offsets below apply only after reassembling one complete measurement from
its indication/notification fragments.

## Medisana BS430 / BS440 / BS444

### Identity and GATT

Match name prefixes case-insensitively:

- `013197`, `013198`, `0202b6`: BS440/BS444 and the 2010 timestamp epoch.
- `0203b`: BS430 and Unix timestamps.
- An unknown name carrying service `000078b2-0000-1000-8000-00805f9b34fb` is
  an unclassified BS44x candidate, not permission to guess its epoch.

| Role | UUID | Use |
|---|---|---|
| Weight service | `000078b2-0000-1000-8000-00805f9b34fb` | Primary service |
| Weight | `00008a21-0000-1000-8000-00805f9b34fb` | Indications |
| Body composition | `00008a22-0000-1000-8000-00805f9b34fb` | Indications |
| Clock command | `00008a81-0000-1000-8000-00805f9b34fb` | Write with response |
| Custom5 | `00008a82-0000-1000-8000-00805f9b34fb` | Optional indications; payload unknown |
| Custom3 | `00008a20-0000-1000-8000-00805f9b34fb` | Read-only; not needed by either reviewed client |

Enable body-composition indications first, weight indications second, and
Custom5 optionally. Then synchronize time with a normal ATT Write Request, not
Reliable Write:

```text
02 <timestamp uint32 little-endian>
```

For BS440/BS444, subtract **1,262,304,000** from current Unix seconds to get
seconds since 2010-01-01T00:00:00Z. BS430 uses Unix seconds directly. The old
`02 7b 7b f6 0d` example is one historical timestamp, not a constant trigger
to replay. Unknown-name units need their epoch established before a time write;
openScale's ±90-day plausibility correction is a heuristic.

### Weight record (`8a21`)

The public hardware-derived example is:

```text
1d 80 25 00 fe 80 0f f4 0d 6a 17 00 ff 01 09 00 00 00 00
```

| Offset | Length | Decoding |
|---:|---:|---|
| 0 | 1 | Flags; bits 5–6 select 00=kg, 01=lb, 10=st:lb |
| 1–2 | 2 | `u16le × 0.01` kg, only for the demonstrated kg mode |
| 3–4 | 2 | Unknown |
| 5–8 | 4 | `u32le` timestamp using the model epoch |
| 9–12 | 4 | Unknown; bytes 9–10 may carry user scoring |
| 13 | 1 | User slot 1–8, or `ff` for unset |
| 14–18 | 5 | Reserved/unknown |

The example decodes to 96.0 kg, user 1 and 2017-06-02T11:22:40Z after applying
the 2010 offset. Do not apply `/100` to lb or stone readings without a capture.

### Feature record (`8a22`)

The corresponding public example is:

```text
6f 80 0f f4 0d 01 21 0c 57 f1 e3 f1 5b f1 23 f0 00 00 00
```

| Offset | Length | Decoding |
|---:|---:|---|
| 0 | 1 | Flags |
| 1–4 | 4 | Timestamp using the same model epoch as weight |
| 5 | 1 | User slot |
| 6–7 | 2 | Raw kCal field; scaling unresolved, so do not publish it as energy |
| 8–9 | 2 | `(u16le & 0x0fff) / 10` body-fat percent |
| 10–11 | 2 | Same decoding for water percent |
| 12–13 | 2 | Same decoding for muscle percent |
| 14–15 | 2 | Same decoding for bone mass in kg |
| 16–18 | 3 | Reserved/unknown |

The example decodes to fat 34.3%, water 48.3%, muscle 34.7%, bone 3.5 kg, user
1 and the same timestamp as the weight record. Mask with `0x0fff` before
scaling.

Associate a weight record with the following feature record before publishing.
Clear pending weight, composition, timestamp and user state at every new
weighing session and on disconnect so one person's data cannot leak into the
next session.

## Other families

- **Beurer/Sanitas/SilverCrest:** service `0xffe0`, characteristic `0xffe1`,
  22-byte big-endian record. Fields are Unix seconds (0–3), weight and bone in
  50 g units (4–5 and 14–15), impedance (6–7), fat/water/muscle in 0.1%
  (8–13), raw BMR/AMR (16–19; units unresolved), and BMI in 0.1 (20–21).
  BF800 live records can set timestamp bit 31 as a flag; mask it with
  `0x7fffffff` before decoding Unix seconds.
  See [Beurer / Sanitas session](#beurer-sanitas-session) for how to get one.
- **Trisa Body Analyze 4.0:** service **`0x7802`**, not `0x78b2`, with an XOR
  challenge-response. Its compact layout uses 24-bit little-endian mantissas
  and signed exponents. The public `df 28 1e 00 fe …` example decodes to
  mantissa 7720 and exponent −2, or 77.20 kg. Timestamp, R1, R2, user and
  status fields occur in that order only when their flags are present. The
  complete example is 20 bytes; shorter records compact rather than retaining
  fixed offsets. R1 seems to be always 0; R2 carries the value, with no
  documented unit. Status bit 0 means the weight is stable, and
  `status & 0x0e` is the impedance state: 0 idle, 2 processing, 4 shoes,
  6 barefoot, 8 finished, 0x0a error.

Both the Medisana BS444 and the Trisa report the manufacturer name "Transtek",
which suggests a shared OEM. That is an inference; their protocols still differ.
The BS444's documented MAC prefix is `E4:54:EB`, a weak hint only.

### Beurer / Sanitas session

Frames start with `e7` or `f7` (`<sb>` below). A few use `e6`/`e9`/`ea` or
`f6`/`f9`/`fa` instead. Which models use the `e` family and which the `f` family
is unresolved.

1. Enable notifications on `0xffe1`.
2. Write `e6 01` (or `f6 01`) and wait for `e6 00 20` (or `f6 00 20`).
3. Write `e9` (or `f9`) and the current Unix time, 4 bytes.
4. Write `<sb> 4f` and the 8-byte big-endian user id. The reply carries a raw
   battery value (scale unknown), thresholds, unit and whether the user exists.

To weigh, write `<sb> 40 <user id>`. The scale sends live weights as
`<sb> 58 <status> <weight>`; answer each with
`<sb> f1 58 <status> <weight high byte>`. Status 0 means stable. It then sends
`<sb> 59 <count> <current> …`; answer each with `<sb> f1 59 <count> <current>`.
The first of these is a header with the user id. The following ones each carry
11 bytes, and two make the 22-byte record. Saved records (`0x41`, delivered as
`0x42`) work the same way without the header.

The YAML also lists the user, threshold, unit and unknown-measurement commands.
`0x32`, `0x43` and `0x49` delete data from the scale.

### Trisa session

For first contact, hold the scale's button for several seconds; which button
and the exact time are not documented. All three indications (`0x8a21`,
`0x8a22`, `0x8a82`) must be enabled after connecting.

- **Pairing:** `0x8a82` delivers `a0` and a 4-byte password. Store it, write
  `21 <password>` and then `22` to `0x8a81`, and disconnect.
- **Reading:** `0x8a82` delivers `a1` and a 4-byte challenge. Write
  `20 <challenge XOR password>`, then `02` and the seconds since 2010-01-01 UTC
  as uint32 little-endian. Measurements arrive on `0x8a21`. Write `22` to finish.

The scale advertises as `11257B*` until a host sets that id, then as `01257B`
followed by the id in uppercase hex.

## Setup, pairing and rebinding

Local clients connect directly. Beurer/Sanitas register a user, Medisana accepts
its clock write, and Trisa completes its application-layer challenge-response
(after a button hold on first contact);
those are distinct from BLE bonding. The reviewed Medisana clients use ordinary
GATT without a proprietary account exchange. Exact bonding behavior on every
model remains a hardware-validation item.

There is no Wi-Fi network to rejoin. Close the previous central, reconnect the
replacement client and repeat the selected family's connection sequence.

No wholesale factory-reset procedure is established for these families. The
Medisana manual documents eight profiles with 30 memory locations each, changed
by overwriting a profile. Guest mode stores nothing on the scale and disables
Bluetooth transmission, so it cannot be used when the goal is to collect a BLE
reading.

## Remaining gaps

Medisana BS430 and BS440 need model-specific captures; non-kg divisors, kCal
scaling, Custom3/Custom5, remaining flags, bonding and offline-history access
are unresolved. Independent source evidence is not a substitute for driving
these scales from this spec.

## References

- [openScale supported scales](https://github.com/oliexdev/openScale/wiki/Supported-scales-in-openScale)
- [openScale Medisana BS444 protocol and public vectors](https://github.com/oliexdev/openScale/wiki/Medisana-BS444)
- [Current openScale Medisana implementation](https://github.com/oliexdev/openScale/blob/35a67c7eea706d0c0cbd6a48b98f7b352960d0a1/android_app/app/src/main/java/com/health/openscale/core/bluetooth/scales/MedisanaBs44xHandler.kt)
- [Independent ble-scale-sync Medisana implementation](https://github.com/KristianP26/ble-scale-sync/blob/ae0da1ef2aae70164fbf04bb7fb8a94d2b8ba6f5/src/scales/medisana-bs44x.ts)
- [openScale Trisa Body Analyze protocol](https://github.com/oliexdev/openScale/wiki/Trisa-Body-Analyze)
- [Medisana BS444 instruction manual](https://www.manualslib.com/manual/1922343/Medisana-Bs-444-Connect.html)
