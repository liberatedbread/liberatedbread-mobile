# EcoFlow Power Stations (BLE)

> **Status**: Research (every wire fact is reported by open clients; nothing driven by this project)
> **Protocol**: BLE (vendor GATT service, ECDH + AES-128-CBC session)
> **Manufacturer**: EcoFlow Inc.
> **Manufacturer Status**: Active. The vendor app needs an account login before it will use Bluetooth.

## Overview

EcoFlow's RIVER, DELTA and DELTA Pro power stations answer a phone directly
over BLE. The vendor app still insists on a server login before it will use
Bluetooth. That login only matters once. A unit is bound to an EcoFlow
account, and the BLE session proves that binding with an MD5 of the account's
numeric user ID followed by the unit's serial. With the user ID held, every
step on this page runs without a network.

This page covers only the phone-direct path. Wi-Fi, MQTT and the vendor cloud
are out of scope.

The machine-readable spec is `device-specs/devices/ecoflow-ble.yaml`. Its
`integration` is `identify_only`. Each command only means something inside a
live, per-connection encrypted session, so a generic renderer cannot drive
one. A consumer needs a dedicated handler for the handshake, the key table
and the per-frame AES. The commands in the spec are written as inner packets
**before** session encryption.

!!! warning "Mains power"
    These units drive real AC inverter outputs. Switching AC off over BLE cuts
    whatever is plugged in. Switching it on energises sockets someone may be
    handling. Once powered off, the unit only comes back from its front panel.
    Watch the unit when you use them, and treat the front panel as the
    authority. This is an unofficial client of an undocumented protocol and is
    not affiliated with EcoFlow.

## Hardware

| Property | Value |
|----------|-------|
| Model families | RIVER 2, RIVER 3, DELTA 2, DELTA 3, DELTA Pro, DELTA Pro 3, DELTA Pro Ultra |
| Radio | BLE GATT |
| Advertised name | `EF-` followed by part of the serial, e.g. `EF-R33…` for a DELTA 2 |
| Manufacturer data | Company ID `0xB5B5` (46517); serial and capability flags inside |
| Category / hierarchy | `energy`, type `portable-power-station` |
| Aliases | RIVER 2 / 2 Max / 2 Pro, RIVER 3 / 3 Plus, DELTA 2 / 2 Max, DELTA 3 / 3 Plus / 3 Max / 3 Ultra, DELTA Pro, DELTA Pro 3, DELTA Pro Ultra |
| Companion apps | EcoFlow (vendor, cross-platform); ha-ef-ble (unofficial Home Assistant integration) |

First-generation RIVER and DELTA units, whose serials have two-letter
prefixes such as `R7`, `D5` or `DA`, use an older protocol that nobody has
documented for BLE. They are not covered. Neither is the DELTA Pro Ultra X
(serial `P101`, name `EF-P10…`): its settings packets use source `0x21`, not
`0x20`, so do not send it the generic V3 commands.

### Identifying a model

Manufacturer data after the company ID:

| Offset | Length | Meaning |
|--------|--------|---------|
| 0 | 1 | Version, `0x13` |
| 1 | 16 | Serial, ASCII (strip NULs) |
| 17 | 1 | Status. One client reads bit 7 as "active" and another reads the byte as battery %. Both may be right; that is unconfirmed. |
| 18 | 1 | Product type |
| 19 | 3 | Not interpreted |
| 22 | 1 | Capability flags: bit 0 encrypted, bit 1 supports verification, bit 2 verified, bits 3-5 encryption type (7, 1 or 0) |

Match the serial against the exact structured prefix rows (two to four
characters) to select its model and payload generation. A sample:

| Serial prefix | Model | Payloads |
|---------------|-------|----------|
| R601, R603 | RIVER 2 | V2 binary |
| R331, R335 | DELTA 2 | V2 binary |
| R351, R354 | DELTA 2 Max (AC at `0x04`) | V2 binary |
| D361, D365 | DELTA 3 1500 (dedicated V2 variant; AC/12 V at `0x05`) | V2 binary |
| DCA, DCC, DCE, DCF, DCG, DCJ, DCK, DCS, DCT, DCU, Z1, R511 | DELTA Pro (V2 auth at `0x32`; AC at `0x04`; R511 12 V at `0x07`) | V2 binary |
| R651, R653 | RIVER 3 | V3 protobuf |
| P231 | DELTA 3 | V3 protobuf |
| PR11, PR12, PR21 | DELTA 3 Air (PR12: 1000 Air, 10 ms UPS) | V3 protobuf |
| MR51, MR54 | DELTA Pro 3 (bank-specific AC fields 15 / 16) | V3 protobuf |
| Y711 | DELTA Pro Ultra (own messages) | V3 protobuf |

`protocol_details.serial_prefixes` in the spec holds the full list. Do not
write to a unit whose prefix is not on it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No new provisioning for BLE. The unit must already be bound to an EcoFlow account. |
| Method | `ble_direct`: connect, subscribe to notify, run the session, authenticate |
| Credential | The owner's own EcoFlow account user ID, looked up once |
| Passphrase protection | not_applicable |
| Confidence | medium (several public clients agree; no hardware run here) |

The user ID is the only credential, and the spec records it as
`credential:user_id`. With it held, the auth token is computed locally from
the user ID and the unit's serial. Binding a new unit to an account is done
in the vendor app and is not described here.

**Factory reset**: unknown. The sources do not say what clears the account
binding, or whether a reset unit can be re-bound without the vendor service.

**Rebinding**: a unit bound to another account answers authentication with
result code 3, "bound to a different account". Moving it means re-binding in
the vendor app.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, at the application layer |
| Security mode | `app_layer` (ECDH session plus account token) |
| Bonding | `none` |
| PIN source | not applicable; the token is derived from user ID + serial |
| One central at a time | Unknown |
| One bond at a time | Not applicable (no OS bond) |
| Confidence | medium |

**Entering pairing mode**: none. The unit accepts a session whenever it is
advertising.

**Unpairing**: no OS bond exists to drop. The account binding is managed in
the vendor app.

**Recovery**: close the vendor app before connecting another client. What
happens to an existing session when a second central connects is not
recorded.

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `00000001-0000-1000-8000-00805f9b34fb` | EcoFlow service | Used by every reviewed client |
| `00000002-0000-1000-8000-00805f9b34fb` | Write | Outer frames from the client |
| `00000003-0000-1000-8000-00805f9b34fb` | Notify | Outer frames from the unit; frames may split or join across notifications |
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | Nordic UART (fallback) | One client falls back to it (write `6e400002-…`, notify `6e400003-…`); which units need it is a hypothesis |

### Outer frame

```
5A 5A | type<<4 | 01 | length u16 LE (body + 2) | body | CRC-16/ARC u16 LE
```

Type 0 carries handshake messages in the clear. Type 1 carries an AES-128-CBC
encrypted inner packet. The CRC covers every byte before it. When reassembling,
find `5A 5A`, wait for `6 + length` bytes and check the CRC. On a bad CRC,
skip two bytes and rescan. If no `5A 5A` is found, keep a trailing single `5A`:
it may be half of a marker split across two notifications.

### Inner packet

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | `AA` |
| 1 | 1 | Version: `0x02` (V2), `0x03` (V3 session and auth), `0x13` (V3 protobuf) |
| 2 | 2 | Payload length, u16 LE |
| 4 | 1 | CRC-8/SMBUS of bytes 0-3 |
| 5 | 1 | Product byte; clients send `0x0D` |
| 6 | 4 | Sequence; clients send zeros |
| 10 | 2 | Zero |
| 12 | 1 | Source address |
| 13 | 1 | Destination address |
| 14 | 2 | `01 01` (versions 3 and 0x13 only; V2 omits these) |
| next | 1 | Command set |
| next | 1 | Command id |
| next | n | Payload |
| end | 2 | CRC-16/ARC u16 LE over every earlier byte |

When the version has bit `0x10` set and sequence byte 0 is non-zero, the unit
XORs every payload byte with sequence byte 0. Undo that before parsing.

Addresses: `0x02` power distribution, `0x03` battery management, `0x04`
inverter and DELTA Pro AC control, `0x05` the generic V2 MPPT/DC route,
`0x07` R511's MPPT/DC route, `0x20`/`0x21` the client, and `0x35` auth
(`0x32` on DELTA Pro).

### Session (encryption type 7)

1. Generate an ephemeral **secp160r1** scalar in `1..n-1`. Send type-0 body
   `01 00 || X || Y`, each coordinate 20 bytes big-endian.
2. The unit replies `01 | status | curve code | its public key`. Require exactly
   40 bytes for the selected secp160r1 point, coordinates below `p`, a point on
   the curve, and neither the peer point nor shared result at infinity. Do not
   truncate another curve's point to 40 bytes.
3. The shared secret is the 20-byte X coordinate. **IV = MD5(shared secret)**,
   and the temporary key is its first 16 bytes.
4. Send type-0 body `02`. The reply is `02` followed by AES-128-CBC
   (temporary key, IV, PKCS#7) of a 16-byte random `srand` and a 2-byte `seed`.
5. Require `seed[0] <= 15` and `seed[1] >= 1`, then calculate
   `offset = seed[0] × 16 + (seed[1] − 1) × 256`. Require a 65,280-byte table
   and `offset + 16 <= 65280` before reading; never wrap a zero row to 255.
   **Session key = MD5(key_table[offset … offset+16] || srand)**.
6. From then on, every inner packet is PKCS#7 padded, encrypted with
   AES-128-CBC under the session key and the same IV, restarting from the IV
   for every frame, and sent in a type-1 outer frame.

The key table is a fixed 65,280-byte vendor constant: 255 rows of 256 bytes,
the same for every unit. It is a vendor asset, so this project does not
reproduce it. An implementer has to source it. The spec's test vectors use one
invented 16-byte entry in its place.

The advertisement can also announce two simpler modes. In type 1 the key is
MD5(serial) and the IV is MD5(reversed serial); each inner packet keeps its
first 5 bytes in the clear and zero-pads the rest. Type 0 is plaintext.

### Authentication

The token payload is always the 32 ASCII characters of **uppercase** hex
MD5(`user_id + serial`): both the owner credential `credential:user_id` and the
unit's exact 16-character serial are required inputs. Select the packet pair by
model; do not rewrite a fixed V3 packet by hand:

| Model / payload row | Status and auth commands | Version | Auth destination | Extra addresses |
|---------------------|--------------------------|---------|------------------|-----------------|
| V2, except DELTA Pro | `v2_auth_status_request`, `v2_authenticate` | `0x02` | `0x35` | none |
| V3 | `v3_auth_status_request`, `v3_authenticate` | `0x03` | `0x35` | `dsrc=01`, `ddst=01` |
| DELTA Pro | `delta_pro_auth_status_request`, `delta_pro_authenticate` | `0x02` | `0x32` | none |

The status request is set `0x35`, id `0x89`, empty payload; authenticate is set
`0x35`, id `0x86`. The reply's one-byte result is 0 success, 1 token needs
refreshing, 2 internal error, 3 bound to another account, 4 not bound,
5 rejected, 6 wrong key, 7 too many devices.

After authenticating, a unit may ask for the time (set `0x01`, id `0x52`).
Status reports may wait until it gets an answer. The spec's
`protocol_details.session` section gives the three-packet reply.

### Status

**V3 (protobuf)**: reports arrive from `0x02` with set `0xFE`, id `0x15`. The
listed status field numbers agree across the RIVER 3, DELTA 3 and DELTA Pro 3
(this does not make generic config field 76 valid on the DELTA Pro 3):

| Field | Number | Type |
|-------|--------|------|
| Battery % | 262 | float |
| Input power total (W) | 3 | float |
| Output power total (W) | 4 | float |
| AC input power (W) | 54 | float |
| AC output power (W, negative while delivering) | 368 | float |
| Solar input power (W) | 361 | float |
| AC output state | 367 | uint32 |
| 12 V output state | 33 | uint32 |
| USB-A1 / USB-C1 state | 13 / 15 | uint32 |
| Max charge / min discharge SOC (%) | 270 / 271 | uint32 |

A port is on when `(state & 3)` is 2 or 3. Unknown protobuf fields are normal:
skip bounded wire types 0 (varint), 1 (fixed64), 2 (length-delimited) and 5
(fixed32), reject groups/invalid types, cap varints at 10 bytes and unsigned 64
bits, and reject every truncated key, value, length or body.

**V2 (fixed offsets, little-endian)**: the power heartbeat (`0x02`, set `0x20`,
id `0x02`) has battery % at byte 14, output W at 15 (u16), input W at 17
(u16), USB state at 24 and 12 V state at 33. The DELTA 2 also has AC input at
112, AC output at 114 and AC state at 120. The charge limits sit in the EMS
heartbeat from `0x03`: max at byte 12, min at byte 43.

### Commands

All commands are inner packets sent inside the session.

V3 settings writes share destination `0x02`, set `0xFE`, id `0x11`, version
`0x13`; each carries one protobuf field. Select the exact row for the connected
serial, especially for mains outputs:

| Scope | Command | Route / payload |
|-------|---------|-----------------|
| RIVER 2 / DELTA 2 / DELTA 3 1500 (D361/D365), not DELTA 2 Max | AC on/off | V2 dst `0x05`, set `0x20`, id `0x42`, `[en, FF×6]` |
| DELTA Pro | AC on/off | V2 dst `0x04`, set `0x20`, id `0x42`, `[en, FF×6]` — not `0x05` |
| DELTA 2 Max (R351/R354) | AC on/off | V2 dst `0x04`, set `0x20`, id `0x42`, `[en, FF×6]` — not `0x05` |
| RIVER 3 / DELTA 3 V3 rows | AC on/off | Generic field 76 (bool) — not DELTA Pro 3 or D361/D365 |
| DELTA Pro 3 | High-/low-voltage AC banks on/off | Fields 15 / 16 (bool), independently — never generic field 76 |
| V2, including DELTA 3 1500, except R511 | 12 V on/off | Dst `0x05`, set `0x20`, id `0x51`, `[en]` |
| R511 only | 12 V on/off | Dst `0x07`, set `0x20`, id `0x51`, `[en]` |
| V3 RIVER 3 / DELTA 3 / DELTA Pro 3 | 12 V on/off | Field 18 (bool) |
| DELTA 2 family + DELTA 3 1500 (V2); DELTA 3 / DELTA Pro 3 (V3) | USB on/off | V2 dst `0x02`, set `0x20`, id `0x22`, `[en]`; V3 field 19 |
| V2 / V3 except DELTA Pro Ultra | Max charge SOC | V2 dst `0x03`, set `0x20`, id `0x31`, `[percent]`; V3 field 33 |
| V2 / V3 except DELTA Pro Ultra | Min discharge SOC | V2 dst `0x03`, set `0x20`, id `0x33`, `[percent]`; V3 field 34 |
| V3 RIVER 3 / DELTA 3 | Power off | Field 3 (bool) |

DELTA Pro Ultra (Y711) uses its own messages: none of the generic V3 rows
apply to it.

For example, generic V3 AC on is `e0 04 01`; DELTA Pro 3 high- and low-bank
on payloads are `78 01` and `80 01 01`. A worked end-to-end example, covering
ECDH, key info, the session key, model-specific auth packets, the encrypted
V3 auth frame, an encrypted AC-on frame and decoded V3/V2 status, is in
`protocol_details.test_vectors`. All of its keys and identifiers are invented.
`tests/test_ecoflow_ble_spec.py` rebuilds every packet and checks its CRCs.

### Firmware update

Mostly unknown. Static analysis of the vendor Android app (6.16.8.24) shows an
update flow for a Wi-Fi module: the phone joins the module's own access point
and sends the image over plain TCP to `192.168.4.1:6093` in 240-byte chunks.
The spec's `firmware_update` feature has the frame layout and sequence. Nobody
has established which retail models contain that module or what it checks before
accepting an image. How the main controller, battery and inverter firmware is
updated is unknown.

## Tools Used

- Source review of the open clients listed below.
- Static analysis of the vendor Android app 6.16.8.24, for the firmware update
  section only. The app was not run.
- No hardware, capture or account was used.

## References

- [rabits/ha-ef-ble](https://github.com/rabits/ha-ef-ble): Apache-2.0 Home Assistant integration, the primary source
- [rabits/ef-ble-reverse](https://github.com/rabits/ef-ble-reverse): Apache-2.0, archived; first published the handshake
- [lollokara/ESP32-Ecoflow-BLE](https://github.com/lollokara/ESP32-Ecoflow-BLE): GPL-3.0 ESP32 port; only its code was relied on (its protocol notes contradict it)
- [anton-ptashnik/ecoflow-api-py](https://github.com/anton-ptashnik/ecoflow-api-py): MIT, archived; observation-based plaintext DELTA 2 client whose frames independently check the CRCs
- [EcoFlow downloads](https://us.ecoflow.com/pages/download): vendor user manuals

## Contributors

- Initial research from public source review
