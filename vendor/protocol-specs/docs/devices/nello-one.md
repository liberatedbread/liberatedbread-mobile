# Nello One Door Opener

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Nello (Locumi Labs)
> **Manufacturer Status**: Shutdown

## Overview

A door opener that wires into an apartment intercom. The maker closed and its server is gone. The device still asks for that server by name without encryption on the link, but each unit encrypts its messages with its own key.

!!! warning "Safety"
    This opens the door of a building. Whoever runs the server it connects to can open the door. Do not put one on an open network.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `device_ui` |
| Confidence | medium (not tried by this project) |

A phone screen flashes the Wi-Fi details into the light sensor.

1. Hold the phone screen on the device while it flashes.
2. Flash bright for 3 seconds, then ten changes of 300 ms.
3. Send four fields: network name, password, short location id, power level. Dark for 100 ms comes before each bit. Bright for 100 ms is 0, 200 ms is 1. Each field ends with a CRC-16 and a 400 ms gap.

### Resetting

Push a thin pin into the hole on the left side. The device then waits for the light code again.

## Pairing

None.

## Protocol Summary

The facts we have are under `protocol_details` in the spec.

## How sure are we?

Fairly sure, from one careful open project. Without the key the messages cannot be read or made.

Not known yet:

- A way to get the key without opening the device.

See `device-specs/devices/nello-one.yaml` for the full spec.
