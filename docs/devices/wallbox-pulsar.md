# Wallbox Pulsar Plus and Pulsar MAX

> **Status**: Spec available, untested against hardware
> **Protocol**: Bluetooth Low Energy, framed JSON
> **Manufacturer**: Wallbox
> **Manufacturer Status**: Active

## Overview

These wall chargers for electric cars take JSON requests over Bluetooth, with no
cloud.

The machine-readable contract is
[`wallbox-pulsar.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/wallbox-pulsar.yaml).

**Does mine fit?** The Bluetooth name is `WB` and digits. Pulsar Plus and Pulsar MAX
are covered. The first Pulsar without Wi-Fi, Copper, Commander and Quasar are not.

## Reading values

A request is the letters `EaE`, the length of the JSON (1 byte), the JSON, and the
sum of all earlier bytes (lowest 8 bits):

```text
{"met":"r_dat","par":null,"id":1}
45 61 45 21 7B ... 7D 66
```

Replies are plain JSON in pieces. Collect them until the outer bracket closes and
check that `id` matches.

`r_dat` gives the state, power in kW, phase currents in tenths of an ampere and
session energy in hundredths of a kWh. The spec lists the state numbers and the
other requests.

A Pulsar MAX uses another Bluetooth service, but newer firmware is reported to use
the Plus one. Look for both.

## Charging and current

- **Current limit** (`w_mxI`): never above the installer's limit or what the
  charger reports. If you do not know the limit, do not set it.
- **Stop**: 0 on a Pulsar Plus, 2 on a Pulsar MAX.
- **Read first**: some Pulsar Plus firmware treats a repeated start or stop as a
  toggle.
- **Lock**: read it back. Older Pulsar Plus firmware can answer without locking.

None of these is an emergency stop. Use the breaker.

## Initial setup

None for Bluetooth. An electrician installs the charger.

**Factory reset**: none found in the guides.

## Pairing

| Unit | Bluetooth PIN |
|---|---|
| Pulsar MAX or Pro made after 1 August 2025, software 6.11 or later | Six digits, on by default |
| Others with software 6.7.17 or later | Optional |
| Older | Probably none |

The owner finds the PIN in the Wallbox app. Five wrong tries in a minute block
connections for five minutes.

## How sure are we?

**Well supported.** The frame, the Bluetooth UUIDs and the main requests. Two open
clients agree. The PIN rules are the maker's.

**Maybes.**

- The energy from the grid: divided by 1000 in the client's code, by 100 in its
  older notes.
- `set_pin`: whether and when it is needed, and what a wrong PIN does.
- Requests of 256 bytes or more.
- Whether a Pulsar MAX shows its service before you connect.

## References

- [botts7/esp32-wallbox](https://github.com/botts7/esp32-wallbox)
- [jagheterfredrik/wallbox-ble](https://github.com/jagheterfredrik/wallbox-ble)
- [Using the Bluetooth PIN](https://support.wallbox.com/na/knowledge-base/how-to-use-the-bluetooth-pin-for-secure-wallbox-charger-connections/)
