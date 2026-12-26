# WaterRower S4 / S5 Monitor (USB)

> **Status**: Identify-only (not tested on hardware)
> **Protocol**: USB serial, 19200 baud, plain text
> **Manufacturer**: WaterRower
> **Manufacturer Status**: Active

## Overview

The S4 and S5 monitors have a USB port that shows up as a serial port. Software can
read distance, strokes, speed, pace and heart rate live, with no account.

The Bluetooth ComModule and SmartRow work differently; see
[WaterRower ComModule / SmartRow](waterrower-smartrow.md).

Machine-readable spec: `device-specs/devices/waterrower-s4-s5.yaml`.

## Reading it

Every line ends in CR LF and is at most 50 bytes.

1. Send `USB`. The monitor answers `_WR_`.
2. Send `IV?`. `IV40200` means an S4 on firmware 2.00.
3. Ask for values, one request every 25 ms at most. `IRD057` asks for the distance;
   `IDD05703E8` answers 1000 m.
4. Send `EXIT` when finished.

The monitor also sends lines on its own: `PING` when idle, `SS` and `SE` at the start
and end of each pull, and `Pxx` for paddle pulses. They can land between a request
and its answer, so match answers by their prefix and address.

| Address | Request | Value |
|---------|---------|-------|
| `057` | `IRD057` | Distance on the display, m |
| `140` | `IRD140` | Strokes |
| `1A9` | `IRS1A9` | Strokes per minute |
| `148` | `IRD148` | Speed, cm/s |
| `1A5`, `1A6` | `IRS1A5`, `IRS1A6` | 500 m pace in seconds, high byte first |
| `1A0` | `IRS1A0` | Heart rate |

!!! warning "Check the firmware first"
    These addresses are for S4 firmware 2.00. The maker says they change between
    versions.

`RESET` restarts the monitor and ends the workout. Do not use it to test the
connection.

## References

- WaterRower's *S4 & S5 USB Protocol*, issue 1.04, which the maker gives to developers
- [waterrower.com](https://www.waterrower.com/)
