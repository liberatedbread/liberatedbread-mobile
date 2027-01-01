# Beurer BM69 / Series 800 Blood Pressure Monitor

> **Status**: Research
> **Protocol**: BLE
> **Manufacturer**: Beurer GmbH
> **Manufacturer Status**: Active (vendor in business; cloud strictly optional)

## Overview

An upper-arm monitor for two users with 200 stored readings. It is sold as the
**BM 69**, in the US as the **BM69W** or **Series 800**, and as the **Sanitas
SBM 69**. It follows the standard Bluetooth Blood Pressure Profile, and
[Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) already reads it
without the vendor app, an account or a cloud.

!!! warning "Medical device"
    Synced readings are a personal log. Never base a medication decision, or a
    decision about seeking care, on them. Both users' readings arrive together,
    so check whose each one is.

Nobody on this project has tried one. An older BM69 without Bluetooth also
exists. The [BM92 / Premium 800](beurer-series800-blood-pressure.md) is a
different monitor.

## Which way round?

The BM69 can look as if it connects backwards. Two separate things are going on:

| | Who serves the data | Who uses it | Known? |
|---|---|---|---|
| **Readings** (`0x1810`) | The monitor | The phone | Yes: both the vendor app and Gadgetbridge work this way |
| **Clock** (`0x1805`) | The phone | A device that asks for the time | The app offers it. Nothing shows the BM69 using it |

For readings, the monitor advertises, the phone connects and the monitor sends.
That is the ordinary direction.

For the clock, HealthManager Pro turns the phone into a Current Time server and
advertises it. It does this for every model it supports, so its presence says
nothing about the BM69. Two facts suggest the BM69 does not need it: the owner
sets the clock by hand on the monitor, and Gadgetbridge works without it.

**Build the ordinary client first.** Add the phone-side clock only if a capture
shows the monitor asking for it. The spec records it under
[`client_hosted_services`](../api/spec-format.md#client_hosted_services-when-the-device-is-the-one-asking).

## Initial Setup

From the vendor app's tutorial for this model:

1. With the display off, hold **SET** for 5 seconds.
2. Set the hour format, date and time with **+** and **-**, confirming each with
   **SET**.
3. At the Bluetooth setting, **ON** or **OFF** flashes. Press **+** to change
   OFF to ON, then confirm with **SET**.
4. Put on the cuff and press **START** to wake the monitor.
5. Press **+** to choose the user memory, then **START** to measure.
6. Sending starts by itself after a successful measurement. Connect then.

Do not ask for a bond first; Gadgetbridge does not. If the phone asks for a code,
look at the monitor's display. The vendor app has an error screen for a wrong
code on this model, but whether the monitor ever shows one is not known.

How to reset it is not known either. Do not use the BM92's button steps.

## Protocol Summary

Connect to `BM69` or `SERIES800` and enable indications on `0x2A35`. One record
arrives per stored reading, then the monitor disconnects. That is the normal end.
Readings can arrive again next time, so skip any you already have.

| Service | Characteristic | Use |
|---|---|---|
| `0x1810` Blood Pressure | `0x2A35` Measurement, indicate | Stored readings |
| `0x180A` Device Information | `0x2A26` firmware, `0x2A27` hardware | Versions |

### Record format

Little-endian. Everything after byte 6 is present only if its flag is set, in
this order:

| Field | Length | Flag |
|---|---|---|
| Flags | 1 | |
| Systolic, diastolic, mean pressure | 3 × 2, SFLOAT | bit 0: kPa instead of mmHg |
| Year (uint16), month, day, hour, minute, second | 7 | bit 1 |
| Pulse, SFLOAT | 2 | bit 2 |
| User memory | 1 | bit 3 |
| Status: bit 2 is an irregular heartbeat | 2 | bit 4 |

An SFLOAT has a signed 12-bit mantissa and, in the top 4 bits, a signed power of
ten. Multiply kPa by 7.50061683 for mmHg.

Example, built from the layout:

```text
1e 78 00 50 00 5d 00 ea 07 0c 1f 08 1e 0f 48 00 02 04 00
120/80 mmHg, mean 93, 2026-12-31 08:30:15, pulse 72, user byte 2, irregular heartbeat
```

The BM85 and BM59 send the pulse with its bytes swapped. The BM69 does not.

There is no known command to start a measurement, set the clock, choose the user
or delete readings over Bluetooth.

## What would settle the open questions

A Bluetooth capture of HealthManager Pro pairing with a BM69 for the first time
and taking one reading. It would show whether the monitor looks for `0x1805` on
the phone or reads `0x2A2B`, who opened that connection, and whether a bond or a
code is involved.

## References

- [Gadgetbridge issue 6687: BM69 / SBM69](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/6687)
- [Beurer BM69W product page](https://www.shop-beurer.com/products/bm69w-automatic-upper-arm-blood-pressure-monitor-bluetooth-xldisplay)
- [Bluetooth SIG Blood Pressure Profile](https://www.bluetooth.com/specifications/specs/blood-pressure-profile-1-1-1/)
- [Bluetooth SIG Current Time Service](https://www.bluetooth.com/specifications/specs/current-time-service-1-1/)
