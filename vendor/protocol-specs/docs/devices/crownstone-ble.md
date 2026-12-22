# Crownstone smart plugs and built-in switches

> **Status**: Complete (documentation summary, untested on hardware)
> **Protocol**: BLE (bluenet connection protocol v5, AES-128-CTR session)
> **Manufacturer**: Crownstone B.V. (Netherlands)
> **Manufacturer Status**: Shutdown (the cloud service is gone and the Android app has been pulled)

Machine-readable spec: [`device-specs/devices/crownstone-ble.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/crownstone-ble.yaml).
Test vectors: `scripts/test_crownstone_ble_spec.py`.

## Overview

Crownstones are Dutch smart plugs and in-wall modules that switch and dim
mains loads, measure power and energy, and form a BLE mesh. Their firmware,
**bluenet**, is open source, and Crownstone published the protocol themselves,
so this page summarises the vendor's own documentation and nothing here was
reverse engineered.

**Why now.** Home Assistant 2026.12, released on 2 December 2026, removed its
Crownstone integration. Its release notes say the Crownstone cloud service has
shut down, and that the Android app left Google Play in 2024. The
hardware never needed the cloud to switch anything. The problem is the keys.

!!! warning "Mains voltage"
    Crownstones switch real loads. The commands that switch a load on, dim
    it, toggle it, lock the switch or clear a safety trip are flagged
    `advanced`; plain Off stays one tap. Locking is persistent and blocks
    every switch command, Off included, until an admin unlocks it. Built-in modules sit behind a wall plate on mains
    wiring: only a qualified person should open that up. Power-cycle a
    built-in at the breaker, never at the module.

## The key problem, and the way out

Each **sphere** (a household) has its own set of 16-byte AES keys: admin,
member and basic access keys, a service-data key for advertisements, a
localization key and three mesh keys. The app generated them at setup and
stored them in the Crownstone cloud. A set-up Crownstone accepts commands only
when they are encrypted with one of those keys, and it encrypts its
advertised state with another.

| Your situation | What you can do |
|---|---|
| You still have the sphere keys (an earlier export, or a phone that holds them) | Full local control with this spec. Nothing changes. |
| You do not have the keys | Power-cycle the unit and use the **keyless recovery** within 60 seconds of power-on. The unit returns to setup mode. Set it up again with keys **you** generate. |

The cloud used to hand keys to a signed-in user through its REST API. The
open-source cloud library's per-sphere key call fetched them from a per-user
`keysV2` resource. That route is now dead. If you exported keys
before the shutdown, keep them. We know of no documented offline export from
the app.

The same recovery path means anyone who can cut and restore power to a unit,
and is standing next to it, can take it over. That is a property of the design,
not a bug in this page.

## Hardware

| Property | Value |
|----------|-------|
| Models (service-data device type) | Plug (1), Built-in (3), Built-in One (5), Plug One (6); also Guidestone beacon (2), USB dongle (4), hub (7) |
| Chipset | Nordic nRF52 family |
| Radio | BLE |
| Category | `switch` (no hierarchy: the controlled vocabulary has no switch domain) |
| Aliases | Crownstone, Crownstone Plug / Plug One, Crownstone Built-in / Built-in One |
| Companion apps | Crownstone (Android version removed from Google Play in 2024) |

## Identification

Each unit sends two advertisements:

- **Connectable, with service data** under 16-bit UUID `0xc001`
  (`0000c001-0000-1000-8000-00805f9b34fb`). The service data is 18 bytes.
  Byte 0 is **6 in setup mode** or **7 in normal mode**. Byte 1 is the device
  type. `0xc002` and `0xc003` belong to older firmware.
- **Non-connectable iBeacon** (Apple company id `0x004c`) carrying the sphere's
  iBeacon UUID. Its address is the connectable address with the last octet
  (as written) changed by one, wrapping within that octet. The pinned
  firmware adds one, so `aa:bb:cc:dd:ee:ff` sends its iBeacon from
  `aa:bb:cc:dd:ee:00`. The upstream protocol prose says subtract one instead.
  Neither is verified on hardware, so accept either neighbour.

`0xc001` sits in the service-data field, not in the advertised service-UUID list. It is
also not a SIG-assigned member UUID, so match on the payload shape as well. The
spec lists it under `service_uuids` only because the schema has no service-data
matcher yet. A scanner that compares advertised service UUIDs alone, as the
mobile app does, will never match on it.

### Advertised state

In **setup mode** the 15 data bytes are plaintext. They carry the switch state,
flags, chip temperature, power factor, real power, the error bitmask and a
counter.

In **normal mode** bytes 2 to 17 are one AES-128-ECB block under the
**service-data key**. Decrypted, the state packet holds:

| Offset | Type | Field |
|---|---|---|
| 0 | u8 | data type (0 = state) |
| 1 | u8 | stone id (unique in the sphere) |
| 2 | u8 | switch state: bit 7 relay, bits 0–6 dimmer % |
| 3 | u8 | flags (dimmer ready, dimming allowed, error, locked, time set, …) |
| 4 | i8 | chip temperature, °C |
| 5 | i8 | power factor × 127 |
| 6 | i16 | real power × 8 (W) |
| 8 | i32 | energy ÷ 64 (J) |
| 12 | u16 | low 16 bits of Unix time, or a counter if no time is set |
| 14 | u8 | extra flags (bit 0: behaviours enabled) |
| 15 | u8 | `0xfa`, the check that decryption worked |

All fields are little-endian. The upstream prose calls the relay "bit 0" in its
own diagram numbering. The firmware's bitfield and the vendor library both put
it at `0x80`.

So the service-data key alone gives passive power and energy monitoring,
without a connection.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` (local, owner-generated keys) |
| Advertised marker | service data `0xc001`, byte 0 = 6 |
| Passphrase protection | not_applicable |
| Confidence | medium (vendor docs and vendor library agree; not run here) |

1. Generate the sphere keys, a sphere id, a stone id, an iBeacon UUID and a
   major and minor value. **Back them up.**
2. Hold the phone close to the unit. Setup mode transmits at low power on
   purpose.
3. Connect to the setup service `24f10000-7d10-4805-bfc1-7663a01c3bff`. Read
   the 16-byte session key (`…0003`), then read the session data. The current
   `…000f` characteristic returns 10 plaintext bytes (protocol 5, nonce,
   validation key) that are used as read. Only the deprecated `…000e` returns a
   16-byte block that must be ECB-decrypted with the session key and then starts
   with `0xcafebabe`.
4. Write the 150-byte setup command (type 0), encrypted with the session key at
   access level 100.
5. Wait for `WAIT_FOR_SUCCESS`, then `SUCCESS`. The unit reboots and
   advertises byte 0 = 7.

**Factory reset.** With the admin key, send command type 1 with payload
`0xdeadbeef`. Without a key, use recovery: power-cycle the unit, and within 60 s
write `ef be ad de` to `24f00009-7d10-4805-bfc1-7663a01c3bff`. The unit
disconnects and drops its transmit power. Reconnect from very close and write
the same bytes again. It reboots into setup mode. Neither route has been run by
this project.

**Rebinding.** There is no network to rejoin. A new phone just needs the keys.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No (no BLE bonding) |
| Security mode | `app_layer` |
| Bonding | `none` |
| One central at a time | Unknown |
| Confidence | medium |

Authorisation is holding a key for the right **access level**: admin (0),
member (1), basic (2), or setup (100). Every client in a sphere shares the same
keys. To revoke one phone you have to reset every unit and set it up with new
keys.

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `24f00000-7d10-4805-bfc1-7663a01c3bff` | Crownstone service | Normal mode |
| `24f0000f-7d10-4805-bfc1-7663a01c3bff` | Session data | Plaintext: protocol, 5-byte nonce, 4-byte validation key |
| `24f0000e-7d10-4805-bfc1-7663a01c3bff` | Session data (deprecated) | The same data, ECB-encrypted with the basic key |
| `24f0000c-7d10-4805-bfc1-7663a01c3bff` | Control | Encrypted control packets |
| `24f0000d-7d10-4805-bfc1-7663a01c3bff` | Result | Encrypted result notifications, sent in multiple parts |
| `24f00009-7d10-4805-bfc1-7663a01c3bff` | Recovery | Unencrypted, keyless reset window after power-on |
| `24f10000-7d10-4805-bfc1-7663a01c3bff` | Setup service | Setup mode only (`…0002` MAC, `…0003` session key, `…000c`/`…000d`/`…000e`/`…000f`) |

### Session envelope

Read the session data after every connect. Each packet then looks like this:

```
packet_nonce[3] | access_level u8 | AES-128-CTR( validation_key[4] | message | zero pad to 16·N )
IV = packet_nonce[3] | session_nonce[5] | 00×8, counter +1 per block
```

After decrypting, check that the first four bytes equal the validation key.
There is **no MAC**. The validation key catches a wrong key, not tampering.
Notifications arrive in parts, each prefixed with a counter byte; 255 marks the
last part.

### Commands

Control packet: `05 | type u16le | size u16le | payload`. Result packet:
`protocol | type u16le | code u16le | size u16le | payload`.

| Command | Type | Payload | Levels |
|---|---|---|---|
| Switch | 20 | u8: 0–100 %, 253 toggle, 254 behaviour, 255 smart-on | admin, member, basic |
| Get state | 2 | state type u16, id u16, persistence u8, reserved u8 | per state |
| Set time | 30 | u32 Unix seconds | admin, member |
| Allow dimming / Lock switch | 40 / 41 | u8 | admin |
| Reset errors | 32 | u32 mask | admin |
| Reboot / Go to DFU | 10 / 11 | — | admin |
| Factory reset | 1 | u32 `0xdeadbeef` | admin |
| Setup | 0 | 150-byte setup packet | setup |

Power-measurement reads (Get state, admin or member):

| State | Type | Value |
|---|---|---|
| Switch state | 129 | u8 (bit 7 relay, bits 0–6 dimmer) |
| Accumulated energy | 130 | i64 µJ |
| Power usage | 131 | i32 mW |
| Chip temperature | 135 | i8 °C |
| Error bitmask | 139 | u32 |

Upstream warns that some admin-writable states can damage the unit if set
wrong. These are the calibration values, current thresholds, PWM period and
relay timing. The spec lists them and declares no command for them.

## Status and integration

The spec is `integration: identify_only`. Every command needs the per-connection
envelope and an owner key, and a generic GATT writer can supply neither. The
spec carries the plaintext control packets, the envelope algorithm and
synthetic vectors, enough for a dedicated client. Broadcast (connectionless)
commands, the mesh, behaviours and the DFU transfer are not covered.

## References

- Crownstone, *bluenet protocol v5.1* and *service data v3*,
  [crownstone/bluenet `docs/protocol`](https://github.com/crownstone/bluenet/tree/b4161ec3d2566ec6c4d07ad14e285dc026fd8c26/docs/protocol)
  (triple licence LGPL-3.0+/Apache-2.0/MIT).
- [crownstone-lib-python-core](https://github.com/crownstone/crownstone-lib-python-core) and
  [crownstone-lib-python-ble](https://github.com/crownstone/crownstone-lib-python-ble), the vendor's
  Python implementation.
- [Home Assistant 2026.12 release notes](https://www.home-assistant.io/blog/2026/12/02/release-202612/),
  which record the integration's removal and the cloud shutdown.

## Contributors

- Initial spec written from the vendor's published documentation (December 2026).
