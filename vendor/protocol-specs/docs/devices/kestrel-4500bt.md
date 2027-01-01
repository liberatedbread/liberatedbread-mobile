# Kestrel 4500 BT Weather Meter

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (serial port)
> **Manufacturer**: Nielsen-Kellerman (Kestrel)
> **Manufacturer Status**: The 4000 series is discontinued

## Overview

A hand-held meter for wind, temperature, humidity and pressure, with its own data log. This
page covers the Bluetooth models of the 4000 series: 4000, 4200, 4250, 4300 and 4500 BT. The
newer 5-series with LiNK is something else.

Machine-readable spec: `device-specs/devices/kestrel-4500bt.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | Bluetooth Classic pairing |
| Confidence | medium |

1. In the meter's menu, open Bluetooth and turn it on.
2. Open Info in the same menu. It shows a four-digit PIN.
3. Pair with that PIN in the host's Bluetooth settings.
4. Open the serial port. On Windows, use the outgoing COM port.

**Factory reset**: none is described.

**Rebinding to a new host**: pair it with the same PIN.

## Pairing

Required. Every meter has its own PIN, so `1234` and `0000` are no use. iPhones can't open
this kind of link.

## Protocol

Plain text. The meter repeats the command, answers, and ends with `>`. Wait up to 3 seconds.

| Command | Send | Answer |
|---------|------|--------|
| Identify | `I`, wait 100 ms, `?`, wait 100 ms, CR | Text up to CR LF and `>` |
| Present values, one line | `O` and CR | `O`, a line, `>` |
| Present values, three lines | `S` and CR | `S`, `>`, three lines, `>` |
| Data log | `b`, wait for the `b` to come back, then CR | `>`, lines with commas, then `***` |

`*`, `---` and `--.-` mean that there is no value. Never show them as 0.

The spec lists the field codes, such as `WS` for wind speed and `BP` for pressure.

Over the cable, use 9600 baud with DTR on and RTS off.

## How sure are we?

**Well supported**, from the maker's Windows program and manuals: the commands, the pauses,
the end markers, the field codes and the PIN on the screen.

**Maybe**:

- We have no sample of an answer. The order of the fields is unknown, and it probably
  differs between models.
- The serial port is probably the standard one, `00001101`. Nobody has looked.
- We don't know which Bluetooth name the meter shows.
- `SC` is not explained anywhere. `TWL` is probably the thermal work limit.

## References

- [Kestrel downloads and manuals](https://kestrelmeters.com/pages/kestrel-downloads-and-manuals)
- [Automatic logging](https://kestrelmeters.com/pages/auto-log-kestrel-4000-5000-series)
