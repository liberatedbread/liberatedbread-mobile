# Casio Bluetooth watches

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Casio
> **Manufacturer Status**: Active

## Overview

G-Shock, Edifice, Pro Trek and other Casio watches with Bluetooth. You can set
the time and alarms with no account. One command set serves about 120 models.

## Setup and Pairing

Hold the connect button for about 3 seconds. The watch then talks for a short
time. Many also look for a phone a few times a day to check the time. Fitness
models advertise all the time.

The name is `CASIO` and the model.

## Protocol

To read a setting, write its number to
`26eb002c-b012-49a8-b1f8-394fb2032b0f`. The value arrives on
`26eb002d-b012-49a8-b1f8-394fb2032b0f`, with the number first. To change it,
write the number and the new value to `26eb002d-…`.

| Number | Setting |
|---|---|
| `09` | Time |
| `10` | Why the watch connected |
| `11` | Automatic time check |
| `13` | Basic settings |
| `15`, `16` | Alarms |
| `18` | Countdown timer |
| `28` | Battery and temperature |

**Read before you write.** Change only what you need, and keep the other bytes.
Models differ.

## How sure are we?

**Well supported:** the services, setting the time, the alarms and the reason
for the connection. They are in the vendor app and in published recordings of
seven models.

**Maybe:**

- The battery number. Its scale differs by model, so it is shown raw.
- Batch reads on the GMW-BZ5000 and GW-BX5600. They were worked out from one recording.
- The first models, such as the GB-5600 and GB-6900. They use other characteristics, known from app code only.

**Not known:** the second byte of an alarm.

## References

- [GShockAPI](https://github.com/izivkov/GShockAPI)
- [GShockTimeServer](https://github.com/izivkov/GShockTimeServer)
- [gshock-ble-tui](https://github.com/garazy/gshock-ble-tui)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/casio-watches.yaml)
