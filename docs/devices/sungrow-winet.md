# Sungrow Inverter with WiNet-S / WiNet-S2

> **Status**: Spec Available (untested)
> **Protocol**: Modbus TCP, port 502
> **Manufacturer**: Sungrow
> **Manufacturer Status**: Active

## Overview

Sungrow string (SG) and hybrid (SH) inverters reach the network through a WiNet-S or WiNet-S2 dongle. The dongle answers Modbus TCP, so readings need no account and no cloud.

## Reading it

- Port 502, unit 1. Function 0x04 reads values, 0x03 reads settings, 0x06 writes them.
- Take 1 off every printed register number.
- 16-bit values are big-endian. 32-bit values have the **low word first**.
- 0xFFFF and 0x7FFF mean "no reading".

Poll `read_common` on every model. On a hybrid also poll `read_hybrid`, which has the battery, load and export. `protocol_details` has the full register tables.

## Setup and reset

Plug in a network cable: the dongle uses DHCP. For Wi-Fi, use the iSolarCloud app over the dongle's hotspot, named `SG-` and the serial number.

| Button | Effect |
|---|---|
| One press | SmartConfig, hotspot off |
| Two presses | Hotspot off |
| Three presses | SmartConfig ends, hotspot on |
| Hold 5 to 10 s | Network mode |
| Hold more than 30 s | Dongle back to factory settings |

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | No |

## Writing it

Start, stop, power limits, feed-in limits and forced battery charging are all documented and all marked advanced. A feed-in limit may be a condition of the grid connection. The maker asks clients not to write settings often through the dongle.

## How sure are we?

**Well supported** (vendor documents): registers, scales, word order, port, button presses, default passwords.

**Maybe**:

- The vendor documents name the Ethernet socket for Modbus. Wi-Fi may or may not work.
- The sign of battery power (5214) is not stated.
- The web paths at 11.11.11.1 and the Bluetooth service come from the app only. The web requests are POST with JSON, and the spec lists the fields. The encrypted form is not known.

Nothing here was run on hardware by this project.

## References

- `device-specs/devices/sungrow-winet.yaml`
