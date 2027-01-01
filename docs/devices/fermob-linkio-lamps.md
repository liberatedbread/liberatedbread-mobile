# Fermob connected lamps (Hoopik, MOOON!, INOUI, Aplô)

> **Status**: Identify-only (untested)
> **Protocol**: BLE (Linkio, scrambled)
> **Manufacturer**: Fermob (radio protocol by Linkio)
> **Manufacturer Status**: Active

## Overview

Fermob garden and table lamps. A phone talks straight to the lamp, with no account and no cloud. A client pairs once and keeps three 16-byte values. After that each message is 20 bytes, scrambled with them.

Other brands use Linkio radios too. They may work the same way, but none was tried.

The machine-readable spec is `device-specs/devices/fermob-linkio-lamps.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | Hoopik L1200, MOOON! H134, H63 and Ø15, INOUI H44, Aplô, LUDO |
| Known to work | Hoopik L1200 only |
| Found by | Advertised service `41c13060-6def-11e5-bcde-0002a5d5c51b` |
| Service after connecting | `41c15000-6def-11e5-bcde-0002a5d5c51b` |
| Characteristic | `00005002-0000-1000-8000-00805f9b34fb` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Switch the lamp off and on, connect, run the key exchange once, and save the three values.

1. Close the Fermob app on every phone nearby. Switch the lamp off and on.
2. Connect, turn on notifications and run protocol_details.pairing_steps. The lamp sends a state event after the last step.
3. Save the public key, private key, nonce and short address before the last step.

**Factory reset:** A button on the lamp. Clears the pairing. Every client must pair again.

Hold the button (Hoopik L1200) (source: Fermob's Hoopik L1200 user guide, 2020):

1. Hold the lamp's button for 10 seconds, until the lamp flashes. The lamp can be paired with a new phone.

**Rebinding:** A client with the saved values connects and turns on notifications. It does not pair again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | none |
| Confidence | medium |

There is no Bluetooth PIN or bond. The public key and the nonce cross the air in the clear while pairing, so someone listening at that moment can work out the private key.

## Protocol Summary

The payload is filled to 15 bytes: one `00`, then `ff`. An XOR check byte goes in front. The 16 bytes are then XORed with a mask, AES-128-ECB of the nonce. The mask never changes, so this keeps out accidents, not attackers. The spec has the pairing steps, the header and a worked example.

The messages below are before scrambling. They cannot be written as they are.

| Command | Message | What it does |
|---------|---------|--------------|
| `turn_on` | `06 41 00 11 {level} 32 00` | Hoopik, dimmable white: on at a level. Send as FIRE with the private key. |
| `turn_off` | `06 41 00 10 32 32 00` | Hoopik, dimmable white: off. Send as FIRE with the private key. |
| `set_tunable_white` | `07 41 00 {on_mode} {cold} {warm} 32 00` | Tunable white models: cold and warm levels. Read from the app. Nobody is known to have tried it outside the app. |
| `get_state` | `0e 42 00 ff ff ff ff ff ff ff ff ff ff ff ff` | Ask for the state. Send as a mesh command (type 2) with the private key and the short address. |
| `unregister` | `01 11` | Forget this client. Send as FIRE with the private key to address ff ff. The lamp flashes three times. **Advanced.** |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Pairing, scrambling and the Hoopik commands. An open integration runs on a real Hoopik L1200.
- The model list and command numbers, from the vendor app.

**Maybe**

- Tunable white on the MOOON!, INOUI and Aplô lamps. The layout is from the app only.
- The unit of the fade time.
- Whether the lamp state must be read again after a reconnect. Two sources disagree.
- The company number `04aa`. Its byte order is not certain.

**Not known**

- The unit of the fade time.
- How cold and warm levels map to kelvin.
- Battery level, groups, scenes, timers and the LUDO commands.
- Where the model number sits in the advertisement.
- Whether lamps from other Linkio brands work the same way.

## References

- [ha-fermob](https://github.com/edouardrosset/ha-fermob)
- [ha-fermob thread](https://community.home-assistant.io/t/fermob-hoopik-gl1200-new-ble-integration-for-home-assistant-no-hub-no-cloud/1010855)
- [Hoopik L1200 user guide](https://media.fermob.com/mediatheque/3_notices_et_fiches/Notices%20utilisation/notice%20HOOP%20L1200%20-0220%20v2.pdf)
- [Fermob connected lighting](https://www.fermob.com/en_int/innovative-connectable-lighting/)
