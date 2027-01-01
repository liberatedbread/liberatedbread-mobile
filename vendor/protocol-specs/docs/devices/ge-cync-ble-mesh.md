# GE Cync / C by GE Bluetooth lights, plugs and switches (Telink BLE mesh)

> **Status**: Spec available (derived from open clients; not tested on hardware here)
> **Protocol**: BLE (Telink proprietary mesh, AES session per connection)
> **Manufacturer**: GE Lighting, a Savant company
> **Manufacturer Status**: Active

## Overview

C by GE, now sold as Cync, put a very large number of Bluetooth bulbs, plugs
and switches into US homes. They form a Telink BLE mesh. This is Telink's own
proprietary mesh from before Bluetooth SIG Mesh, and AwoX, EGLO, Briloner and
Lidl Livarno lights use it too. The Cync phone app talks to this mesh
directly, so any phone or computer that holds the mesh credentials can do the
same with no cloud involved.

GE Lighting (a Savant company) still sells Cync and runs its app and cloud,
so the status is *active*. The spec exists because the original C by GE line
is no longer made, and because a mesh whose credentials were never saved
cannot be recovered once the account is gone. See
[When the export is no longer possible](#when-the-export-is-no-longer-possible).

The machine-readable spec is
`device-specs/devices/ge-cync-ble-mesh.yaml`. Its stdlib test,
`tests/test_ge_cync_ble_mesh_spec.py`, rebuilds every vector on this page
from the stated rules.

!!! note "Out of scope: the Wi-Fi path"
    The older Cync Wi-Fi ("Direct Connect") products pair a Telink radio with
    a Wi-Fi chip, and that BLE side **is** covered here. Newer single-chip
    Wi-Fi products may not be: the vendor app marks nearly all of them as
    Bluetooth SIG mesh, and nobody has established whether they join the
    Telink mesh.

    The Wi-Fi path is not covered. It talks TLS to the Cync cloud (the vendor
    app is configured with `cm.gelighting.com`, TCP port 23779), and replacing
    it locally needs a LAN server that impersonates the cloud and a DNS
    override (see [cync-lan](https://github.com/baudneo/cync-lan)). That needs
    its own spec.

## Hardware

| Property | Value |
|----------|-------|
| Models | C by GE / Cync Bluetooth bulbs (soft white, tunable white, full colour), plugs, in-wall switches; older two-chip Cync Wi-Fi products on their BLE side |
| Chipset | As the vendor app declares it, not a teardown. Bluetooth-only: Telink TLSR8269 or TLSR8258. Two-chip Wi-Fi: one of those plus Realtek RTL8711AM, RTL8710BX or RTL8720. Newer single-chip Wi-Fi: Realtek RTL8720CM or ESP32-C3. C-Reach and Sol: Telink TLSR8267 plus MediaTek MT7688AN |
| Address prefix | `A4:C1:38` (Telink) seen on bulbs; not on every node |
| Radio | BLE 4.x, Telink proprietary mesh |
| Category | `light` |
| Companion app | Cync (Android `com.ge.cbyge`, iOS `com.ge.cbyge1`), formerly C by GE |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, once, in the Cync app |
| Method | `cloud_account` (one-time credential export by the owner) |
| Advertised name | The mesh name; `telink_mesh1` before setup or after a reset (how the vendor app reads it, not seen on the air here) |
| Passphrase protection | not_applicable |
| Confidence | medium (four open clients agree; not replayed here) |

Every device must first be set up in the Cync app on the owner's account.
That is when the mesh name and password are created and each device gets
its mesh address. After that, **the owner exports their own mesh
credentials once from their Cync account**, for example with cync2mqtt's
exporter. The export contains:

- per mesh: the **mesh name** (a 12-character hex string in the exports
  seen) and the **mesh password** (a short decimal number that open clients
  call the *access key*);
- per device: its display name, BLE address, 16-bit **mesh address** and
  **device type**.

The spec treats these as owner-supplied values: `credential:mesh_name`,
`credential:mesh_password`, `credential:ble_address`, `credential:device_type`
and `credential:node_address`. The BLE address selects the connected entry node
and supplies its packet nonce; device type selects the controls it can offer.
Run the export again after adding or replacing a device. Nothing afterwards
needs the cloud.

### When the export is no longer possible

If the account is lost, the cloud shuts down, or the export path is
withdrawn:

- A mesh whose credentials **were saved** keeps working with this spec
  indefinitely.
- A mesh whose credentials **were never saved** cannot be logged in to.
  There is no BLE request that reads the name or password back, and a wrong
  login is refused (`0x0e`).
- The only way out then is a factory reset of every device. A reset bulb
  must be provisioned again, and the Cync app does that through the cloud.
  Generic Telink meshes have an open way to set new credentials (see
  [Re-provisioning](#re-provisioning-hypothesis-for-cync)), but nobody has
  shown it working on a Cync bulb.

**Export the credentials while the account still works, and keep the
export safe.** With the name and password, anyone in radio range can
control every light on the mesh.

### Factory reset

From Cync's support page. Neither sequence has been run by this project. Use
a fixture on a plain on/off switch or a switched power strip, not a dimmer
or three-way lamp.

| Firmware | Sequence | Confirmation |
|---|---|---|
| Current | Start off. On 1 s, off 1 s, five times. | The bulb flashes |
| Older | Off 5 s. On 8 s, off 2 s, five times, then on. | The bulb flashes 3 times |

A reset removes the bulb from its mesh. No source describes a reset for
plugs or switches.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, at the application layer (mesh login); no BLE bonding |
| Security mode | `app_layer` |
| Bonding | `none` |
| One central at a time | Unknown |
| Confidence | medium |

Connect to **any** node of the mesh with the public address type. That one
connection reaches every node, because the node relays over the mesh.
cync2mqtt calls the link "finicky". If login or notifications fail, try
another node from the export, preferably a BLE-only bulb: some Wi-Fi-capable
nodes are hard to use from Linux BlueZ. Close the Cync app first.

## Protocol Summary

### BLE Services

| UUID | Name | Use |
|------|------|-----|
| `00010203-0405-0607-0809-0a0b0c0d1910` | Telink mesh service | Holds the four characteristics below |
| `00010203-0405-0607-0809-0a0b0c0d1911` | Status | Notify; encrypted status packets. Write `01` after login |
| `00010203-0405-0607-0809-0a0b0c0d1912` | Command | Encrypted 20-byte command packets, written without response |
| `00010203-0405-0607-0809-0a0b0c0d1913` | OTA | Telink firmware channel; never written by a control client |
| `00010203-0405-0607-0809-0a0b0c0d1914` | Pairing / login | Login challenge and reply |

### The Telink AES ("TE")

Every AES operation in the protocol is AES-128-ECB with **all three byte
strings reversed**: `TE(key, data) = reverse(AES(reverse(key),
reverse(data)))`. Inputs shorter than 16 bytes are zero-padded first. If you
leave out the reversals, the key looks plausible but never logs in.

### Login and session key

1. `name16` and `pass16` are the mesh name and password as ASCII,
   zero-padded to 16 bytes. Let `np = name16 XOR pass16`.
2. Pick 8 random bytes `R_c`. Compute `proof = TE(R_c ‖ 00×8, np)[0:8]`.
3. Write `0c ‖ R_c ‖ proof` (17 bytes) to `…1914` with response, then read
   `…1914`.
4. If byte 0 is `0d`, the login worked and bytes 1–8 are the device random
   `R_d`. If it is `0e`, the name or password is wrong. No client checks
   bytes 9–16.
5. Compute the session key `SK = TE(np, R_c ‖ R_d)`.
6. Enable notifications on `…1911`, then write `01` to it. This starts the
   status reports.

### Command packets (`…1912`)

| Bytes | Field | Sent |
|---|---|---|
| 0–2 | sequence (little-endian; a 16-bit counter in 0–1, byte 2 = 0) | clear |
| 3–4 | MAC (2 bytes) | clear |
| 5–6 | destination mesh address, little-endian | encrypted |
| 7 | opcode | encrypted |
| 8–9 | vendor id `0x0211` → `11 02` | encrypted |
| 10–19 | parameters, zero-padded | encrypted |

`A` is the BLE address **of the node you are connected to**, least
significant byte first (`aa:bb:cc:dd:ee:ff` gives `ff ee dd cc bb aa`).

- MAC: `T = TE(SK, A[0:4] ‖ 01 ‖ P[0:3] ‖ 0f)`. XOR `T[0:15]` with
  `P[5:20]`, then `M = TE(SK, T)`. Bytes 3–4 are `M[0:2]`.
- Keystream: `KS = TE(SK, 00 ‖ A[0:4] ‖ 01 ‖ P[0:3])`. Encrypted bytes 5–19
  are `P[5:20] XOR KS[0:15]`.

Compute the MAC over the plaintext first, then encrypt. Never reuse a
sequence value within a session.

### Notifications (`…1911`)

Bytes 0–2 are the sequence, 3–4 the source mesh address and 5–6 the MAC, all
in clear. Let the nonce be `N = A[0:3] ‖ D[0:5]`. Decrypt bytes 7 onward with
`TE(SK, 00 ‖ N)`. To check the MAC, compute `TE(SK, N ‖ len)` with
`len = len(D) − 7`, XOR it with the plaintext, and encrypt again. The first
two bytes must equal `D[5:7]`. The AwoX client checks this; the Cync clients
do not. A client implementing this spec **must** verify it before accepting
the packet or changing consumer state. Drop a mismatch without interpreting
its opcode or either status record; merely logging the mismatch is not enough.

**Status report, opcode `0xdc`**: two 4-byte records at bytes 10–13 and
14–17.

| Byte | Meaning |
|---|---|
| node | low byte of the device's mesh address |
| online | `0` = empty or offline record; skip it |
| level | bit 7 = RGB mode; bits 0–6 = brightness 0–100 (0 = off) |
| colour | white mode: colour temperature 0–100; RGB mode: `RRRGGGBB` |

Reports also arrive for changes made by the Cync app or a wall switch.

### Commands

The destination is a 16-bit mesh address:

- one node: `1`–`0x7fff`; exports give `1`–`255`;
- a group: `0x8000 | id` (Telink convention; Cync's group ids are not
  documented);
- every node: `0xffff`;
- only the node you are connected to: `0x0000`.

| Action | Opcode | Parameters |
|---|---|---|
| On / off | `d0` | `01` / `00` |
| Brightness | `d2` | one byte, 0–100 (cync2mqtt sends 1–4 as 5) |
| Colour temperature | `e2` | `05`, then 1–100 (1 = warmest) |
| RGB | `e2` | `04 r g b` |
| Status query | `da` | none; laurel sends it to `0xffff` |

Colour temperature is a position on the bulb's white range, not kelvin.
cync2mqtt maps it linearly in mireds onto 2000–7000 K, which is its own
assumption. Which controls a device has depends on the device type in the
export; plugs and plain switches take on/off only. The spec's
`protocol_details.device_types` lists the types the open clients know.

### What an advertisement says

This is how the Cync app (6.20.0) reads a scan result. It has not been
checked against a real node here.

- The Bluetooth name is the mesh name. A name equal to your exported mesh
  name is strong evidence that the node is yours. `telink_mesh1` means a node
  that is not set up.
- Manufacturer data under company 529 (`0x0211`) holds a record that starts
  `11 02`. The record is at byte 6 of the payload if `11 02` is there and the
  payload is longer than 12 bytes, otherwise at byte 0.
- Byte 6 of the record is the **device type**, in the same numbering as the
  export. A client can use it instead of asking the owner.
- On Wi-Fi models, bytes 11–16 of the record are the Wi-Fi MAC address.
- A 6-byte payload starting `11 22` says nothing about the device.

Other Telink mesh lights, such as BlissLights, send the same company id and the
same `11 02`. So the spec has no scan matcher. Read the type only from a node
that carries your mesh name. The proof is that the node accepts your mesh login.

### Re-provisioning (hypothesis for Cync)

On generic Telink and AwoX meshes, a client that has logged in can write new
credentials to `…1914` as three records: `04 ‖ TE(SK, new_name16)`,
`05 ‖ TE(SK, new_pass16)` and `06 ‖ TE(SK, new_ltk16)`. A reply of `07`
means the device accepted them. A bulb that has been factory reset needs
the factory-default login first. The Cync app uses `telink_mesh1` / `123`.
The spec records this route so it is not lost. It does not apply it to Cync.

## Worked example (invented values)

| Value | Hex |
|---|---|
| Mesh name / password | `b7d0e2c4a615` / `246813` |
| `R_c` | `0123456789abcdef` |
| Login write | `0c0123456789abcdef41184f0c182f52f1` |
| `R_d` | `fedcba9876543210` |
| Session key | `d62b4b6a9fbfc2267e4a9898307ff0f4` |
| Connected node | `00:00:5e:00:53:2a` (documentation range) |
| Power on node 7, sequence `0x1234` (plain) | `34120000000700d0110201000000000000000000` |
| … on the wire | `341200f7d0b9dbbbd5cfad0c10af08150fdbf2dc` |

The spec's `protocol_details.test_vectors` has the brightness,
colour-temperature, RGB, group and broadcast commands, and one decrypted
`0xdc` report.

## Firmware update

This comes from a static reading of the Cync Android app. No update was run
or captured here.

For Bluetooth-only products, the app logs in to the node and writes the image
to `…1913` without response, while the node keeps running:

| Packet | Bytes |
|---|---|
| Data | index (uint16 little-endian, from 0), 16 image bytes, CRC-16 (little-endian) |
| End | index = number of data packets, no data, CRC-16 |

The CRC covers everything before it (reflected polynomial `0xa001`, initial
value `0xffff`). A short last chunk is padded with `00`; the AwoX client uses
the same framing but pads with `ff`. Wi-Fi products are updated another way,
which is not described here.

The app gets the image address, size and MD5 from Cync's cloud. The reply has
no signature field, and the app checks only the size of the download. Whether
the node checks more is unknown.

A control client must never write `…1913` or send opcode `0xc6`. No stock image
is available to restore a node, and no replacement firmware is known to work on
any Cync board.

## Sources

All facts were derived from these sources. No code was copied.

- [juanboro/cync2mqtt](https://github.com/juanboro/cync2mqtt) (Apache-2.0),
  commit `63dee12`: mesh layer, opcodes, status parse, scaling, export
  contents.
- [google/python-laurel](https://github.com/google/python-laurel)
  (Apache-2.0): the original C by GE client, vendor id and status query.
- [google/python-dimond](https://github.com/google/python-dimond)
  (Apache-2.0): Telink login and packet crypto.
- [Leiaz/python-awox-mesh-light](https://github.com/Leiaz/python-awox-mesh-light)
  (MIT): an independent transcription for AwoX, with login reply codes, the
  notification MAC check, set-mesh records and OTA packets.
- [vpaeder/telinkpp](https://github.com/vpaeder/telinkpp) (GPL-3.0, facts
  only): service UUID, group and connected-node addressing, generic opcodes.
- Cync Android app 6.20.0.54634, static reading: advertisement layout,
  default login, chips per device type and firmware packets.
- [Cync factory reset instructions](https://cyncsupport.gelighting.com/factory-reset-your-device).

## Open questions

- Whether a real node's advertisement looks the way the app expects, and what
  the four bytes after `11 02` hold.
- Whether `0xda` also gets a `0xdb` reply, and in what layout.
- What Cync's group ids are, and whether `0xffff` and `0x0000` behave as they
  do on generic Telink meshes.
- Whether a reset bulb takes the app's default login.
- Whether a node verifies a firmware image beyond the packet CRC, and what it
  does after an interrupted transfer.
- Whether the newer single-chip Wi-Fi products join or relay the Telink mesh.
- Which opcodes sensors, fans, multi-element switches and scenes use.
