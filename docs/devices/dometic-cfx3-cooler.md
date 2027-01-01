# Dometic CFX3 coolers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Dometic
> **Manufacturer Status**: Active

## Overview

The CFX3 is a portable compressor cooler. On Wi-Fi it talks short JSON messages on TCP port 13142, with no account and no password.

You can read and set temperatures, turn it on and off, and read the supply voltage and the alarms.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi and Bluetooth LE |
| Port | TCP 13142 |
| Port | 13142 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | unknown |
| Confidence | medium |

Local control does not need the app after the cooler is on a network.

**Direct to the cooler**

1. Turn on Wi-Fi in the cooler menu.
2. Join the Wi-Fi network of the cooler, with the password from its menu or manual.
3. Connect to TCP port 13142 and send the ping. Expect: The answer {"ddmp":[4]}.

**Home network through the app**

1. Add the cooler in the Dometic app, and enter the home Wi-Fi details.
2. Find the cooler with the UDP search, or find its address in the router.

**Factory reset**: No reset steps were found.

**New phone or network**: Change the network in the app.

## Pairing

Wi-Fi control has no login. Bluetooth pairing is not known.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Cooler control (Bluetooth) `537a0300-0995-481f-926c-1604e23fd515` | `537a0301-0995-481f-926c-1604e23fd515` | write | Write |
| Cooler control (Bluetooth) `537a0300-0995-481f-926c-1604e23fd515` | `537a0302-0995-481f-926c-1604e23fd515` | notify | Notify |
| Second service `537a0400-0995-481f-926c-1604e23fd515` | `537a0401-0995-481f-926c-1604e23fd515` | write | Unknown 1 |
| Second service `537a0400-0995-481f-926c-1604e23fd515` | `537a0402-0995-481f-926c-1604e23fd515` | notify | Unknown 2 |

| Message | JSON |
|---|---|
| Say hello. The cooler answers [4]. | `{"ddmp":[2]}` |
| Confirm a message from the cooler. | `{"ddmp":[4]}` |
| Ask for all values of a one-compartment cooler. | `{"ddmp":[1,1,0,0,129]}` |
| Ask for all values of a cooler with an ice maker. | `{"ddmp":[1,2,0,0,129]}` |
| Ask for all values of a two-compartment cooler. | `{"ddmp":[1,3,0,0,129]}` |
| Ask for the temperature of compartment 1. | `{"ddmp":[1,0,1,1,1]}` |
| Ask for the temperature of compartment 2. | `{"ddmp":[1,16,1,1,1]}` |
| Ask for the set temperature of compartment 1. | `{"ddmp":[1,0,2,1,1]}` |
| Ask for the supply voltage. | `{"ddmp":[1,0,1,3,1]}` |
| Turn the cooler on. | `{"ddmp":[0,0,0,3,1,1]}` |
| Turn the cooler off. | `{"ddmp":[0,0,0,3,1,0]}` |
| Set the temperature of compartment 1 or 2. | `{"ddmp":[0,{compartment},2,1,1,{low},{high}]}` |
| Choose how early the cooler stops to save the car battery. | `{"ddmp":[0,0,2,3,1,{level}]}` |

| Topic | Numbers | Type |
|---|---|---|
| serial number | `0, 193, 0, 0` | text |
| number of compartments | `0, 128, 0, 1` | u8 |
| number of ice makers | `0, 129, 0, 1` | u8 |
| compartment power | `0, 0, 1, 1` | bool |
| measured temperature | `0, 1, 1, 1` | temp |
| set temperature | `0, 2, 1, 1` | temp |
| lid open | `0, 8, 1, 1` | bool |
| allowed temperature range | `0, 128, 1, 1` | two temps |
| recommended temperature range | `0, 129, 1, 1` | two temps |
| temperature history, hour / day / week | `0, 64, 65, 66, 1, 1` | history |
| shown unit, 0 Celsius, 1 Fahrenheit | `0, 0, 2, 1` | u8 |
| cooler power | `0, 0, 3, 1` | bool |
| supply voltage | `0, 1, 3, 1` | tenths of a volt |
| battery protection level | `0, 2, 3, 1` | u8 |
| power source, 0 AC, 1 DC, 2 solar | `0, 5, 3, 1` | u8 |
| ice maker power | `0, 6, 3, 1` | bool |
| DC current history, hour / day / week | `0, 64, 65, 66, 3, 1` | history |
| probe errors, large compartment: open, short | `0, 1, 2, 4, 1` | bool |
| communication alarm | `0, 3, 4, 1` | bool |
| valve error | `0, 9, 4, 1` | bool |
| probe errors, small compartment: open, short | `0, 17, 18, 4, 1` | bool |
| fan voltage, compressor start, compressor speed, controller heat errors | `0, 50, 51, 52, 53, 4, 1` | bool |
| temperature alert | `0, 0, 5, 1` | bool |
| lid alert | `0, 1, 5, 1` | bool |
| voltage alert | `0, 2, 5, 1` | bool |
| name | `0, 0, 6, 1` | text |
| Wi-Fi on | `0, 1, 6, 1` | bool |
| Bluetooth on | `0, 3, 6, 1` | bool |
| joined a home network | `0, 8, 6, 1` | bool |

See `device-specs/devices/dometic-cfx3-cooler.yaml` for every field.

## How sure are we?

Well supported:

- The Wi-Fi messages and topics. Three open clients and the vendor app use them.
- The `DDMD` search on UDP port 13142. The vendor app sends it, and the cooler answers with `id`, `name` and `pid`.
- The Bluetooth messages. The vendor app sends the same number lists as plain bytes.

Maybes:

- The names of the battery protection levels.

Still unknown:

- The message form of the second Bluetooth service, which newer products use.
- The CFX5 and CFX2 topics.
- Dometic air conditioners and batteries. Their apps use ffe0 and other numbers that we could not explain.

## References

- [keshavdv/dometic-cfx3](https://github.com/keshavdv/dometic-cfx3)
- [andrewbackway/esphome-dometic_cfx_wifi](https://github.com/andrewbackway/esphome-dometic_cfx_wifi)
- [JS-DE-Tech/hacs-dometic-cfx3](https://github.com/JS-DE-Tech/hacs-dometic-cfx3)
