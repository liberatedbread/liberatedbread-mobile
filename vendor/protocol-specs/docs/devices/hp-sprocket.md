# HP Sprocket Photo Printers

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic and BLE
> **Manufacturer**: HP

## Overview

Small photo printers. The first Sprocket and the Plus take short commands on a
serial port and the picture as a file push. The 2-in-1 uses the same frame with
other command numbers. The 200, Select, Studio and 400 use a newer message system.
The 500 and the 600 (Studio Plus) work in other ways and are not covered.

## Initial Setup

Turn the printer on and pair it. For the first family, a plain Bluetooth file
share of a JPEG may be enough to print.

**Factory reset**: not recorded.

## Protocol Summary

**First family.** Each command has 34 bytes: `1b 2a 48 50 00 00`, a two-byte
command, data, zeros. `01 00` asks for the printer's details. The picture goes to
the file push service.

**Newer family.** Service `6822d239-7b61-4718-bdc1-189221946209`. A message is a
command number and its data. It is cut into packets whose first byte counts from 1,
with the top bit set on the last one. Send `81 0a 01 00` first, then
`81 24 00 10`. After that, command 4 reads attributes, 8 reads the status and 12
starts a print.

## How sure are we?

- **Read in the app's code**: the first family's frame and info reply, the newer
  family's packets, link setup, status and print steps.
- **Maybe**: the cancel command. The app has its number but never sends it.
- **Unknown**: the 500 and 600.

## References

- [mmirgttam/sprocketslayer](https://github.com/mmirgttam/sprocketslayer)
- [oliexdev/openZinkBooth](https://github.com/oliexdev/openZinkBooth)

See `device-specs/devices/hp-sprocket.yaml` for the full spec.
