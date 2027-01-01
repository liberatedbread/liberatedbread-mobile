# Domyos bikes and ellipticals

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Domyos (Decathlon)
> **Manufacturer Status**: Active

## Overview

These Decathlon machines send speed, cadence, distance, energy and heart rate in one Bluetooth message. You can also set the resistance, and the incline of an elliptical.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE, through a Microchip serial module |
| Bluetooth name | `Domyos-Bike…`, `Domyos-EL…` |
| Advertised service | `49535343-fe7d-4ae5-8fa9-9fafd205e455` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

The time between polls is our choice.

1. Close the vendor app on every phone nearby.
2. Scan for the device and connect.
3. Turn on notifications.
4. Send init_1 and init_2.
5. Send poll again and again. Every two hundred milliseconds is a good start. Expect: Values arrive.
6. Join the two parts of each message. Expect: 26 bytes.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Serial link `49535343-fe7d-4ae5-8fa9-9fafd205e455` | `49535343-8841-43f4-a8d4-ecbe34729bb3` | write, write_without_response | Command |
| Serial link `49535343-fe7d-4ae5-8fa9-9fafd205e455` | `49535343-1e4d-4bd9-ba61-23c647249616` | notify | Values |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `poll` | `f0 ac 9c` | Ask for the values. Send it again and again. | reported |
| `init_1` | `f0 c8 01 b9` | First message after connecting. | reported |
| `init_2` | `f0 c9 b9` | Second message after connecting. | reported |
| `begin_1` | `f0 a3 93` | Start of a session, part 1. | reported |
| `begin_2` | `f0 a4 94` | Start of a session, part 2. | reported |
| `begin_3` | `f0 a5 95` | Start of a session, part 3. | reported |
| `begin_4` | `f0 ab 9b` | Start of a session, part 4. | reported |
| `begin_5` | `f0 c4 03 b7` | Start of a session, part 5. | reported |
| `stop` | `f0 c8 00 b8` | Stop the session. | hypothesis |
| `set_resistance` | `f0 ad ff ff ff ff ff ff ff ff {step} ff ff ff ff ff ff 00 01 ff ff ff {sum}` | Set the resistance step. | reported, advanced |
| `set_incline` | `f0 e3 {incline_code} {sum}` | Ellipticals only. Set the incline. | hypothesis, advanced |

| Command | Bytes |
|---|---|
| Ask for the values. Send it again and again. | `f0 ac 9c` |
| First message after connecting. | `f0 c8 01 b9` |
| Second message after connecting. | `f0 c9 b9` |
| Start of a session, part 1. | `f0 a3 93` |
| Start of a session, part 2. | `f0 a4 94` |
| Start of a session, part 3. | `f0 a5 95` |
| Start of a session, part 4. | `f0 ab 9b` |
| Start of a session, part 5. | `f0 c4 03 b7` |
| Stop the session. | `f0 c8 00 b8` |
| Set the resistance step. | `f0 ad ff ff ff ff ff ff ff ff {step} ff ff ff ff ff ff 00 01 ff ff ff {sum}` |
| Ellipticals only. Set the incline. | `f0 e3 {incline_code} {sum}` |

See `device-specs/devices/domyos-bikes-ellipticals.yaml` for every field.

## How sure are we?

Well supported:

- The place of each value in the message. The app reads it this way.
- The poll, start and resistance messages. An open program uses them on real machines.

Maybes:

- That the incline is in percent.
- The number that sets the incline. The open program sends the incline plus 1. The vendor app sends the plain number.
- The stop message. The open program has it but does not use it on bikes.
- If every model needs the start messages.

Still unknown:

- The long messages that fill the console display.
- Most button codes.
- Treadmills. The app treats them in another way.

## References

- [qdomyos-zwift, Domyos bike](https://github.com/cagnulein/qdomyos-zwift/tree/afd4f90db35ed7ee29c76a6c19b84de4cf558922/src/devices/domyosbike)
