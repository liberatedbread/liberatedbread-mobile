# Lenz Heated Wear Battery Packs (rcB series)

> **Status**: Spec Available (static analysis; untested on hardware)
> **Protocol**: BLE GATT, ASCII records
> **Manufacturer**: Lenz Products
> **Manufacturer Status**: Active

!!! warning "This controls heat against the skin"

    Start low, keep Off one tap away, and do not use it on anyone who cannot
    feel or react to heat. What a pack does when the Bluetooth link drops is
    not known. Try a new client on a garment nobody is wearing.

## Overview

The Bluetooth radio sits in the battery pack, so one spec covers the socks,
gloves, vests, trousers and insoles the packs power. A pair of socks is two
packs with two separate connections. No account or cloud service is involved
in local control.

## Hardware

The second character of the pack name gives the model.

| Character | Pack | Article |
|-----------|------|---------|
| A | rcB 1200 insole | 1700 / 1701 |
| B, D | rcB 1200 | 1330 |
| C, E | rcB 1800 | 1340 |
| F | Sauer (partner brand) | |
| G | Sana HIGHPOWER (sister brand) | 48010 |
| I | rcB 1400 | 1345 |
| J | rcB 2000 | 1350 |

The Lenz Heat Pack (article 1325) has no Bluetooth.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `L`, model, state, generation, serial: `LCBB0000000001` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

The third character is the current state: `P` pairing, `L` charging, `B`
normal, `G` with an LED belt attached. The fourth is the protocol generation,
`A` (older) or `B`.

**Factory reset**: none found in the manual or the app.

**Rebinding**: nothing to rebind. Close the vendor app first, because it
reconnects by itself and writes its own stored level again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No bonding call or credential in the app |
| Security mode | `none` |
| Bonding | Unknown |
| Confidence | Medium |

**Entering pairing mode**: hold the pack's button for about 10 seconds until
the lights blink, then let go at once. The mode lasts 2 minutes. The vendor app
only offers packs in this state. Whether the pack itself refuses other clients
is not known.

## Protocol Summary

| UUID | Role |
|------|------|
| `0000190d-0000-1000-8000-00805f9b34fb` | Heat service, generation B |
| `0000180d-0000-1000-8000-00805f9b34fb` | Heat service, generation A |
| `00002a37-0000-1000-8000-00805f9b34fb` | Control record, in either service, written with response |
| `00002a29-0000-1000-8000-00805f9b34fb` | Pack state, read |
| `00002a26-0000-1000-8000-00805f9b34fb` | Firmware version, read |

`180d` and `2a37` are the standard Heart Rate UUIDs. Never use them to
recognise a pack.

### Writing (generation B)

Nine decimal numbers, separated by commas, as ASCII text:

`command,heat,led_off,interval,on_minutes,off_minutes,red,green,blue`

| Example | Meaning |
|---------|---------|
| `0,0,0,0,1,1,0,0,0` | Off |
| `0,3,0,0,1,1,0,0,0` | Constant heat, level 3 of 9 |
| `0,4,0,1,10,5,0,0,0` | Level 4, 10 minutes on and 5 off |
| `4,0,0,0,1,1,0,0,0` | Flash the lights (also sets heat to 0) |

Each write replaces every setting. Generation A packs take only three numbers,
`0,heat,led_off`.

### Reading

`2a29` returns text separated by semicolons: pack name, heat level, battery
percent, current, state signal, processor temperature, battery voltage, then
on generation B three LED module fields and the interval switch. The units of
the middle fields are not known. The app reads it about once a second and uses
no notifications.

## What is not known

- What the pack does on link loss, and whether it needs repeated writes.
- How the nine app levels relate to the three on the pack's button.
- Whether pairing mode is enforced by the pack.

## References

- [Machine-readable spec](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/lenz-heat-battery.yaml)
- [Vendor manual, insole rcB 1200 (PDF)](https://cdn.shopify.com/s/files/1/0254/0388/3572/files/lithium_pack_insole_rcB_1200_Manual_online_A02.pdf)
- [Lenz heat app help centre](https://lenzproducts.com/en/apps/help-center)
