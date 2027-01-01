# BlissLights Sky Lite 2.0 (legacy Telink)

> **Status**: Identify-only spec; untested by this project
> **Protocol**: BLE GATT, Telink encrypted mesh session
> **Manufacturer**: BlissLights LLC
> **Manufacturer Status**: Active; legacy app distribution is at risk

## Overview

The 2021-era Sky Lite 2.0 uses the **legacy BlissLights app**, not BlissHome.
Its local protocol supports direct BLE without a vendor cloud once the current
mesh credentials are known. The preserved app also has a source-supported
account-free provisioning path and local QR credential sharing.

The machine-readable spec is
`device-specs/devices/blisslights-sky-lite-2.yaml`. It contains the complete
session/framing algorithms, synthetic known-answer vectors, command parameters,
state layouts, setup/rebinding instructions and firmware safety gates.
`identify_only` is deliberate: this repository does not ship the dedicated
encrypted-session handler, and generic consumers must not send the documented
writes.

A third-party integration author reports **one read-only live session** on
2026-09-13: firmware `V001.14`, device type `0x34`, successful login and
state/config/version reads. That was not a project hardware test, and the
unit's retail SKU is unknown. Power/scene/full-control writes are source-derived,
not project-live-tested.

## Hardware and support boundary

| Model / evidence | What is established |
|------------------|---------------------|
| Sky Lite 2.0 / QS17ABG (`2AAV8QS-17ABG`) | Green-laser FCC manual documents the legacy Bluetooth app generation. Require post-login device type `0x34` before control. |
| Sky Lite 2.0 / QS17ABW (`2AAV8QS-17ABW`) | Blue-laser FCC manual documents the same app generation. Require the same `0x34` gate; no variant-specific command capture exists. |
| Unknown retail projector, device type `0x34`, firmware `V001.14` | The third-party author's read-only live profile. It does not establish a retail SKU or another firmware branch. |

Do **not** apply this spec to BlissGlow strips, the original Sky Lite, Evolve,
Cloud, Radia, Ember, Velarus, Oblivia, H2Orb, pre-2021 products, or another
Telink device. BlissGlow shares the app generation but has different commands
and no validated projector-integration compatibility.

## Initial Setup and credentials

A factory-mesh unit needs no provisioning before a dedicated client can log in.
The published factory constants are mesh name `telink_mesh0` and password `123`.
Use them only if the unit is actually still at factory state. After provisioning,
the app uses a phone-derived 12-lowercase-hex mesh name and retains the mesh
password. That current name/password is an **owner credential**.

The safest setup choice depends on what remains available:

1. **Current credentials:** reuse the factory or privately exported current
   mesh name/password, then perform read-only identity/state queries.
2. **A working phone:** use the legacy app's local **Share QR** flow to preserve
   the same mesh on another phone. A QR share contains owner secrets. Never
   post, upload, log or commit it; the spec contains no real QR payload.
3. **No usable credential:** the preserved app's source supports fresh local
   provisioning without signing in. Hold the top button through six flashes,
   releasing when flashing stops, while adding the exact model in the app.
   This route is unverified on hardware and **replaces the previous phone's
   mesh membership**. Use Share instead whenever an authorized phone remains.

No generic re-provisioning byte sequence is declared. Fresh offline app
installation and provisioning still need a physical test.

### Pairing and rebinding

No OS-level Bluetooth bond is required. `pairing.required: true` refers to the
application-layer challenge/response on every connection. Only one active
controller may use the light at a time: close the legacy app and other local
controllers before connecting. QR sharing authorizes multiple phones but does
not permit simultaneous connections.

For a new phone, prefer Share QR. For a replacement client with the same current
credentials, make a fresh login with new random challenges and revalidate device
type `0x34`; do not replay an old session key.

### Factory reset

A full factory reset is **unknown**. The six-flash procedure is provisioning and
membership replacement, not proof that scenes, timers or every setting were
cleared. Power-cycling is a troubleshooting step. App-side Remove Device clears
an app record, not demonstrably the projector's mesh or settings.

## Strict identity

The scan-visible signals are **not unique to BlissLights**:

- service `00010203-0405-0607-0809-0a0b0c0d1910`;
- Bluetooth company ID `0x0211` and manufacturer payload prefix `11 02`;
- a Telink OUI;
- local name `telink_mesh0` or a 12-lowercase-hex mesh name.

Other Telink products can share them, so the spec deliberately declares no
automatic product matcher. Manually select the exact legacy projector, complete
the authenticated login, send the read-only `44 fd` query and require device
type `0x34`. Any authentication failure, malformed response or other device type
means **no controls**. A successful generic Telink login alone is insufficient.

## Protocol Summary

### GATT

| UUID | Role |
|------|------|
| `00010203-0405-0607-0809-0a0b0c0d1910` | Legacy Telink mesh service |
| `00010203-0405-0607-0809-0a0b0c0d1914` | Dynamic 17-byte login write/read |
| `00010203-0405-0607-0809-0a0b0c0d1912` | Encrypted 20-byte command writes |
| `00010203-0405-0607-0809-0a0b0c0d1911` | Authenticated/encrypted 20-byte notifications |
| `00010203-0405-0607-0809-0a0b0c0d1913` | OTA data; documentary only, write-disabled |

Subscribe to `1911` before login. The complete UUIDs above are abbreviated only
in the surrounding prose when the full prefix is unambiguous; use the table's
canonical values in an implementation.

### Session establishment

For ordinary AES-128-ECB block encryption `AES`, the Telink primitives are:

```text
RAW(key, block) = AES(reverse(key), reverse(block))
E(key, block)   = reverse(RAW(key, block))
```

Pad each mesh credential to 16 bytes with trailing NULs and XOR them to make
`key0`. A safe client rejects credentials longer than 16 bytes instead of
truncating them. For each connection:

1. Generate eight cryptographically random bytes `rand1`.
2. Write `0c || rand1 || reverse(RAW(pad16(rand1), key0)[8..15])` to `1914`.
   The reversed argument order is intentional.
3. Read exactly 17 bytes `op || rand2[8] || check[8]`. Require `op == 0x0d`;
   anything else is a failure. `0x0e` is the login-failure opcode the vendor
   app recognises (from static analysis, not a capture); `0x0c` is the request
   opcode, not a rejection.
4. Verify `check` against
   `reverse(RAW(pad16(rand2), key0)[8..15])` in constant time.
5. Only then derive `session_key = E(key0, rand1 || rand2)`.

Disconnect and discard state on every failure. Reverse the six display-order
BLE address octets to obtain `mac_le`; never put a real address or derived
session key in shared logs.

### Commands and notifications

Command frames are exactly 20 bytes before and after encryption:

```text
sequence_u24le | auth_mac[2] | mesh_address_u16le | f0 | 11 02 | params[10]
```

The sequence stays plaintext; offsets 3–4 receive the authentication MAC and
offsets 5–19 are encrypted. The bounded live profile uses mesh address `0x0000`.
The spec gives the exact command IV, CBC-MAC/CTR steps and a complete encrypted
`48` query vector. Do not send broadcast control writes or guess mesh addresses.

Notifications are also exactly 20 bytes. Decrypt offsets 7–19, then verify the
two-byte MAC at offsets 5–6 in constant time **before parsing**. Ordinary vendor
responses inside the authenticated 13-byte payload start `ea 11 02`. Reject
wrong lengths, prefixes, unknown selectors and nonzero declared padding. While
waiting for a query response, ignore the other authenticated notifications the
spec lists, such as the unsolicited `49` scene/loop update, and keep waiting.

| Params before encryption | Purpose |
|--------------------------|---------|
| `48` | Read LED state |
| `44 ff` | Read global config |
| `44 fd` | Read device type; require `0x34` |
| `44 fb` | Read printable ASCII firmware version |
| `41 on 01` | Source-derived power write (`on` is 0 or 1) |
| `41 scene 00` | Source-derived scene selection |
| `47 r g b laser motor brightness breathe` | Source-derived full LED write; all raw bytes |

Built-in scene IDs are 1–6, 8 and 9; existing DIY slots are 10–19. Scene 7 is
not assigned here, and selecting a DIY slot does not document DIY editing. Read
state before a `47` write and preserve every field the user did not intend to
change. Motor/breathe zero means off and nonzero means on. Raw channels are not
percentages.

The `48` response carries red, green, blue, laser, motor, brightness and breathe.
It has no authoritative on/off bit; nonzero output channels are only an
unverified heuristic. The `44 ff` response carries motor, brightness, on/off
countdown hours, default/last scene, loop time and loop flag. Timer-disabled and
loop-time semantics remain bounded in the spec rather than guessed.

## Firmware update: no executable OTA

The legacy app performs local Telink OTA after obtaining an image, but this
project provides **no OTA entry, upload command or generic update button**.
Two incompatible image layouts exist: an older projector branch with a
big-endian CRC-32 trailer and a newer projector/strip layout whose trailer
algorithm is unresolved. The app metadata has no image hash or signature, and
device-side acceptance/downgrade enforcement is unknown.

Never select an image by filename, cross projector branches, or move an image
between projector and strip families. A future advanced implementation first
needs the exact SKU/hardware revision, authenticated `devType`, `productUUID`,
current version, explicit target/version direction, validated target format, a
verified wired full-flash backup with read-back hash, and a demonstrated restore
on that same batch. `productUUID` and recovery are currently unresolved, so OTA
is not implementable. Unversioned/test-named images and automatic retries are
prohibited.

## Verification

`python -m pytest -q tests/test_blisslights_specs.py` transcribes the spec with
an independent standard-library AES implementation and checks its synthetic
login, command, notification, state and Evolve DP vectors. Negative tests cover
login rejection/check mismatch, packet length/MAC corruption, bad envelope and
padding, wrong device type, unsafe OTA exposure, invalid HSV ranges and unknown
themes. No fixture contains a real credential or network identifier.

## References

- [Sky Lite 2.0 vendor user guide](https://cdn.shopify.com/s/files/1/0336/3763/0092/files/SKYLite_RGB_MULTI_additional_languages.pdf?v=1726783836)
- [FCC QS17ABG manual](https://fccid.io/2AAV8QS-17ABG/User-Manual/USER-MANUAL-5277768)
- [FCC QS17ABW manual](https://fccid.io/2AAV8QS-17ABW/User-Manual/Users-Manual-5139253)
- [Legacy app setup, sharing and re-provisioning instructions](https://blisslights.com/pages/app-tips)
- [Pinned protocol document and third-party live evidence](https://github.com/vik-pfqld/blisslights-telink-ha/blob/27614384c5b27557354bc2bd4f458fbdfc807404/PROTOCOL.md)
- [Pinned MIT direct-BLE implementation](https://github.com/vik-pfqld/blisslights-telink-ha/tree/27614384c5b27557354bc2bd4f458fbdfc807404)
