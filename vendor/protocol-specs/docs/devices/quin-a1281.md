# Quin / Daviky Rotating Pill Dispenser (A-1281)

> **Status**: Spec Available
> **Protocol**: Bluetooth Classic SPP (BLE for discovery only)
> **Manufacturer**: ZHUHAI QUIN TECHNOLOGY CO., LTD. (brand Daviky)
> **Manufacturer Status**: Active

## Overview

A locked dispenser whose carousel turns to the next compartment when one of up
to six daily alarms comes due. It uses the same PillCalendar app as the
[A170 and A1310](quin-pillcalendar.md) and the same kind of link, but a
different set of frames.

Everything here comes from reading the vendor's Android app. **Nothing has been
tried on a dispenser.** Machine-readable spec:
`device-specs/devices/quin-a1281.yaml`.

## Connecting

1. Wake it: press any key or shake it gently. Bluetooth drops when the screen
   sleeps, so keep it lit.
2. Scan BLE for the name `A-1281` and keep the address.
3. Open an insecure RFCOMM socket to the Serial Port Profile
   (`00001101-0000-1000-8000-00805f9b34fb`) at that address. No pairing.
4. Ask for the firmware, then 100 ms later the serial number. The link is ready
   when both have answered.

## Frames

```
phone → dispenser   23 23 23  <group>  <operation>  <length u16 BE>  <data>
dispenser → phone   23 ?? ??  <group>  <operation>  <2 bytes>        <data>
               or   24        <group>  <operation>  <2 bytes>        <data>
```

The length counts the whole frame. There is no checksum. Group `01` sets and
`02` asks.

| Command | Frame | Reply data |
|---|---|---|
| `query_serial_number` | `23 23 23 02 06 00 07` | 13 ASCII bytes (15 in the short form) |
| `query_firmware_version` | `23 23 23 02 07 00 07` | 3 bytes, `a.b.c` |
| `query_ring` | `23 23 23 02 08 00 07` | ring 1-3, volume 1-4 |
| `set_ring` / `set_ring_volume` | `23 23 23 01 09 00 09 <ring> <volume>` | none parsed |
| `set_clock` | `23 23 23 01 01 00 0B hh mm ss 00` | none parsed |
| `set_alarms` | `23 23 23 01 02 00 1F` + 6 × `hh mm on 00` | none parsed; **advanced** |
| `clear_all_alarms` | the same with 24 zero bytes | none parsed; **advanced** |

Volume is 1 silent, 2 low, 3 medium, 4 loud. The A170 counts from 0 instead.

Example, 08:30 and 20:00 on, the rest unused:

```
23 23 23 01 02 00 1F  08 1E 01 00  14 00 01 00  00 00 00 00
                      00 00 00 00  00 00 00 00  00 00 00 00
```

One frame replaces all six alarms, and the dispenser can't report what it
holds. A client has to keep its own copy and always send the full set. Every
alarm is daily: there is no date and no weekday choice.

## Not offered

The app has no battery query for this model. It does have a firmware upload,
but the way it ends looks like a mistake in the app and no image has been
found, so the spec describes it and offers no command.

## References

- [PillCalendar on Google Play](https://play.google.com/store/apps/details?id=com.quin.pillcalendar)
- [Common Bluetooth Classic Patterns](../protocols/bluetooth-classic-common.md)

## Contributors

- @claude - static analysis of the vendor Android app, spec and page
