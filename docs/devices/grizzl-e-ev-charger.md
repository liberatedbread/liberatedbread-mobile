# Grizzl-E Wi-Fi EV Chargers

> **Status**: Spec Available (untested). Readings only
> **Protocol**: WiFi (HTTP)
> **Manufacturer**: United Chargers
> **Manufacturer Status**: Active. Using your own charging server costs $199 since September 2025

## Overview

Home chargers for electric cars. The maker now charges for pointing one at a charging
server of your own, but the charger's own web page is still free, and one request to it
gives all its readings.

The facts come from an open
[Home Assistant integration](https://github.com/mclare/grizzl_e-for-HA). This project has
not tried them on a charger.

Machine-readable spec: `device-specs/devices/grizzl-e-ev-charger.yaml`. Where this page
and the spec disagree, the spec wins.

!!! warning "Set a password"
    The page has none until the owner sets one under **Page Access**. Never open the
    charger to the internet.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with the maker's manual |
| Method | `device_ui` |
| Found by | Router's device list, then `POST /main` |
| Passphrase protection | unknown |
| Confidence | low (the way onto the network is not covered) |

## Pairing

None. HTTP Basic sign-in once a password is set.

## HTTP Endpoints

| Method | Path | Description |
|--------|------|-------------|
| POST | `/main` | Everything the page shows, as JSON |

| Field | Meaning |
|-------|---------|
| `state` | 0 power-up, 1 self-test, 2 standby, 3 connected, 4 charging, 5 complete, 6 disabled, 7 error |
| `powerMeas`, `curMeas1`, `voltMeas1` | Watts, amperes, volts |
| `sessionEnergy`, `totalEnergy` | kWh |
| `sessionTime` | Seconds |
| `temperature1`, `temperature2` | °C |

On the Duo, the second cable is `powerMeas2`, `state2` and so on, but its current is
`curMeas1C2`.

## Not solved yet

Changing the current limit or the schedule without the maker's cloud.

## References

- [Grizzl-E for Home Assistant](https://github.com/mclare/grizzl_e-for-HA)
- [United Chargers user manuals](https://grizzl-e.com/user-manuals)
