# PETKIT Eversweet Fountains

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (framed commands with an app-layer login)
> **Manufacturer**: PETKIT
> **Manufacturer Status**: Active — protocol closed, PETKIT app in the stores

## Overview

Eversweet pet fountains (W4, W5, CTW2 and CTW3 families) have a local BLE
protocol. A client can read the pump, water, filter and battery state, switch
the fountain on and off, change the mode, and edit the light and
do-not-disturb settings. Each connection starts with a login.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised names | `Petkit_W4…`, `Petkit_W5…`, `Petkit_CTW2`, `Petkit_CTW3…` |
| Battery and motion sensor | CTW3 only |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No. A fountain from the app needs its existing secret |
| Method | `ble_direct` with a login |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Subscribe to `aaa1` and wait 0.5 s.
2. Send command 213 and keep the eight-byte device ID.
3. Send command 86 with the eight-byte secret. Use zeros if the ID is zero.
4. Send command 84 with the time.

The fountain drops a client that skips the login.

**Factory reset**: a physical reset is said to clear the secret, but the
button steps are not in the manuals that were read.

!!! warning "Do not run command 73 casually"
    It writes a new ID and secret. The vendor app then loses the fountain.

## Pairing

No Bluetooth pairing. The secret goes over the air in the clear. Only one
client can connect at a time, so close the app first.

## Protocol Summary

### BLE Services

| UUID | Name | Properties |
|------|------|-----------|
| `0000aaa1-0000-1000-8000-00805f9b34fb` | Replies | notify |
| `0000aaa2-0000-1000-8000-00805f9b34fb` | Commands | write without response |

### Frame

```
fa fc fd | command | type | sequence | length u16 LE | data | fb
```

Type 1 is a request and type 2 an answer. Numbers inside the data are high
byte first. There is no checksum.

### Commands

| Command | Purpose |
|---------|---------|
| 210 | Read state |
| 211 / 221 | Read / write settings |
| 220 | Power and mode. Two bytes, or three on CTW3 |
| 222 | Reset the filter counter |
| 66 | Battery |
| 230 | State push from the fountain; answer with `01` |
| 83 | Firmware update mode |

The CTW3 uses its own state and settings tables. Both sets are in the spec.
Before you write settings, read them, change one value and write the whole
block back.

See `device-specs/devices/petkit-eversweet.yaml` for the full
machine-readable spec.

## How sure are we?

- **Well supported**: the frame, the login, the state tables and the CTW3
  mode frames. Open clients and the vendor app agree. This project has not
  tested them.
- **Sources disagree about command 220 on W4, W5 and CTW2**: the app sends
  power, then mode. One open client sends the mode, then zero. The spec uses
  the app's form.
- **Sources disagree about byte order**: older notes read the device ID and
  the battery voltage low byte first. The app reads both high byte first.
- **Sources disagree about the time zone byte**: the app sends the UTC offset
  plus 12. One client always sends 13.
- **Unknown**: the reset steps, a few CTW3 state bytes and the device
  information reply.

## References

- [aavdberg/ha-petkit](https://github.com/aavdberg/ha-petkit)
- [slespersen/PetkitW5BLEMQTT](https://github.com/slespersen/PetkitW5BLEMQTT)
- [phldgmn/ha-petkit-ble](https://github.com/phldgmn/ha-petkit-ble)
- [PETKIT W5 BLE protocol notes](https://github.com/mr-ransel/petkit-ble-reverse-engineering/blob/main/W5_BLE_PROTOCOL.md)
- [Eversweet Solo 2 user manual](https://www.manua.ls/petkit/eversweet-solo-2/manual)
