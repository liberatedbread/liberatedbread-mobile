# Fitbit Aria Air FB203 H01/A16 — local BLE

> **Status**: Spec available; capture-backed community evidence, untested on hardware here
> **Protocol**: BLE GATT, vendor AES-128-CCM authenticated indications
> **Manufacturer**: Fitbit
> **Integration**: Identify-only; a dedicated authenticated-indication handler is required

## Scope

Only **Aria Air FB203, hardware H01, firmware/software A16** is covered. Other
firmware is unknown. Aria Air has no Wi-Fi. It does not use the
[original Aria FB201 HTTP protocol](fitbit-aria-fb201.md), and **Aria 2 FB202 is
explicitly unsupported** by both documents.

A nearby BLE central with the scale's provisioned 16-byte key can receive live
weight indications without the Fitbit cloud or app. This is not a generic
standard-weight-scale binding: the unit mapping, offline/history behavior and
production deduplication rules are unresolved, and this repository ships no
dedicated handler. No generic mobile weight entity is claimed.

## Hardware, identity and manual

| Property | Value |
|----------|-------|
| Model | Fitbit Aria Air FB203 |
| Capture-backed revisions | Hardware H01; firmware and software A16 |
| Radio | BLE only |
| FCC ID | XRAFB203 (printed in the manual) |
| Advertised name | `Aria Air` |
| Manual | [Fitbit Aria Air v1.1 user manual (vendor PDF)](https://staticcs.fitbit.com/content/assets/help/manuals/manual_aria_air_en_US.pdf) |

The exact name is a candidate filter only. Before decoding, require Device
Information model FB203, hardware H01 and firmware/software A16, then require
the vendor characteristic below. The advertised Weight Scale service
`0000181d-0000-1000-8000-00805f9b34fb` is a shared SIG service and **must never
be the only identity matcher**.

The scale advertises even asleep and stops while connected. It normally accepts
a connection only while awake after someone steps on; early refusals can occur.
An optional active-scan response carries company `0x018e`, an awake-status byte
and the private scale address. Passive or short-window scans can miss it, so do
not require that response for identification or publish the address. The Device
Information serial number is reported as `F-31-<address>`, so it exposes the
same address and must not be logged either.

## GATT surface

| Service | Characteristic | Role |
|---------|----------------|------|
| Device Information `0000180a-0000-1000-8000-00805f9b34fb` | Model `00002a24-0000-1000-8000-00805f9b34fb`, hardware `00002a27-0000-1000-8000-00805f9b34fb`, firmware `00002a26-0000-1000-8000-00805f9b34fb`, software `00002a28-0000-1000-8000-00805f9b34fb` | Require FB203 / H01 / A16 / A16 |
| Weight Scale `0000181d-0000-1000-8000-00805f9b34fb` | `67b0ab2c-8323-427a-b1c9-70324bb5e228` | Vendor indicate; 19-byte encrypted weigh-in |
| Same | Weight Scale Feature `00002a9e-0000-1000-8000-00805f9b34fb` | Reads `00 00 00 00` on the documented unit |
| Vendor provisioning `26f33a00-52a8-414b-99a2-1db75c99c032` | `26f33a01-52a8-414b-99a2-1db75c99c032` | Read one-byte status; write a 16-byte key only when unlinked |
| Nordic legacy DFU `00001530-1212-efde-1523-785feabcd123` | Not enumerated here | **Read-only listing; never write** |

Weight is **not** delivered on standard Weight Measurement
`00002a9d-0000-1000-8000-00805f9b34fb`.

### CCCD quirk

The vendor characteristic declares **indicate**, but the captured working
client writes `01 00` to its Client Characteristic Configuration descriptor
`00002902-0000-1000-8000-00805f9b34fb`—the notification bit. Do not substitute
`02 00` merely because the property says indicate. Confirm every ATT
indication; host BLE stacks normally do this automatically.

## Setup and key handling

### Existing provisioned scale

1. Close the Fitbit app and other centrals. Supply the existing 16-byte key via
   private storage; never print it in diagnostics.
2. Step on the scale and connect **without bonding**. Enforce the model,
   hardware, firmware and vendor-characteristic identity gates.
3. Write CCCD `01 00` and receive indications.
4. Authenticate/decrypt each packet before producing a value. Preserve the raw
   unit flag and let the owner select the unit shown on the scale.

No account, PIN or cloud session is needed for this exchange.

#### Getting the existing key

The Fitbit app writes the 16-byte key to
`26f33a01-52a8-414b-99a2-1db75c99c032` when it links the scale. The community
source reads it from an Android Bluetooth log of that moment (reported, not
replayed here):

1. In Android Developer options, enable the **full** (not filtered) Bluetooth
   HCI snoop log, then turn Bluetooth off and on.
2. Remove the scale in the Fitbit app, do the
   [two-stage reset](#pairing-reset-and-rebinding), and set the scale up again.
3. Take an Android bug report (`adb bugreport`) and extract
   `FS/data/misc/bluetooth/logs/btsnoop_hci.log`.
4. Find the 16-byte write to that characteristic. Those bytes are the key.

A log of an earlier setup works only if the scale has not been re-linked since:
each re-link replaces the key. Keep both the log and the key private. This
route needs the Fitbit app and account; provisioning an unlinked scale, below,
does not.

### Unlinked scale

Read the provisioning characteristic. Exactly `00` means unlinked and `01`
means linked; other lengths/values are unsupported. **Only after reading `00`**,
generate a cryptographically random 16-byte key, write exactly those bytes to
the same characteristic and store the key privately. Then use the existing-key
flow above.

Never write a new key after status `01`: doing so replaces the owner's key.
This local first-writer provisioning was reported by the community source but
was not executed by this project.

The key authenticates health data for anyone within Bluetooth range. Do not
commit it or reuse the test's throwaway key. Transfer it to a replacement
central through private storage.

## Pairing, reset and rebinding

**Pairing:** none. The scale accepts an unbonded connection, with no pairing
button or PIN. The provisioned key is application-level encryption material,
not a Bluetooth bond. Only one central can usefully hold the connection; close
competing readers and retry after waking the scale. There is no OS bond to
forget when changing readers.

**Factory reset:** the vendor manual requires **two separate holds**, not one:

1. Touch and hold the back button for five seconds until the display flashes
   `ota`.
2. Touch and hold it for another five seconds until the display shows `clr`.

The manual says the scale is then reset. Community evidence reports provision
status returns to `00` and setup creates a new key. Stored-measurement
retention is unknown. Reset only when deliberate re-provisioning/key rotation
is intended; deleting one reader's key is enough to withdraw that reader, but
cannot revoke copies already exported.

**Rebinding:** there is no Wi-Fi network to rejoin and no bond to move.
Disconnect the old central, transfer the existing key privately, wake the scale
and repeat the strict identity and CCCD steps. Factory reset is not required
merely to change readers.

## Authenticated weigh-in frame

Each vendor indication is exactly **19 bytes**:

| Offset | Size | Meaning |
|--------|------|---------|
| 0 | 8 | CCM nonce |
| 8 | 8 | CCM authentication tag |
| 16 | 3 | Ciphertext |

Use AES-128-CCM (FIPS 197 AES with RFC 3610 CCM), the per-scale 16-byte key,
the packet's eight-byte nonce, an eight-byte tag and **no associated data**.
The CCM counter-length field is seven bytes. `B0` is:

```text
1e || nonce[8] || 00 00 00 00 00 00 03
```

The flags encode no AAD, tag length eight and counter length seven. CBC-MAC
covers `B0`, then the three plaintext bytes padded with 13 zeros. Counter
blocks are `06 || nonce || counter` with a seven-byte big-endian counter:
counter zero encrypts the tag and counter one encrypts the plaintext. The wire
order is **nonce || tag || ciphertext**, unlike the ciphertext || tag order many
AEAD APIs return.

Reject non-19-byte packets, non-16-byte keys and every tag mismatch. Compare
tags in constant time and never turn an authentication failure into a zero or
partial reading.

Authenticated plaintext is:

| Offset | Size | Meaning |
|--------|------|---------|
| 0 | 1 | Raw unit flag; 1 was observed, but its kg/lb mapping is unknown |
| 1 | 2 | Unsigned little-endian weight in hundredths |

The numeric value is `weight_hundredths / 100` in the **owner-selected unit
shown on the scale**. Do not infer kilograms from flag 1 or invent mappings for
other flags. The manual's back-button unit selection changes the display, but
its relationship to the flag is not established.

Repeated indications and unexplained extra values were reported. This document
does not define a session/deduplication policy or claim every packet is a new
weigh-in. Offline storage is unknown: every researched capture had a subscribed
client, and no history-read protocol is declared.

## Firmware boundary and verification

The Nordic legacy DFU service is present in the reported GATT map, but no
entry, image, signing, bootloader identity or recovery behavior was established.
Never write to it from this document; a bad write may brick the scale. No
stack-default update command is asserted.

The pinned community source documents real H01/A16 app/scale captures and had
**23/23 decoder tests passing** in the retained research on 2026-11-27. This is
attributed researcher evidence, not independent hardware reproduction here.

`tests/test_fitbit_aria_air_fb203_spec.py` contains an independent
standard-library AES-128/CCM transcription and reproduces both synthetic
vectors in the YAML. It checks exact encode/decode output, raw flag and
hundredths parsing, wrong-key rejection, modification of every wire region and
invalid key/packet lengths. It imports neither the community implementation nor
third-party cryptography. All key, nonce and weight values are invented.

## References

- [Fitbit Aria Air FB203 manual](https://staticcs.fitbit.com/content/assets/help/manuals/manual_aria_air_en_US.pdf)
- [H01/A16 protocol notes at the pinned revision](https://github.com/BigWebstas/ha-fitbit-aria-air/blob/d43708a1eb6acee368bde5a06b34208c9ece88f8/docs/PROTOCOL.md)
- [Researcher's authenticated decoder](https://github.com/BigWebstas/ha-fitbit-aria-air/blob/d43708a1eb6acee368bde5a06b34208c9ece88f8/custom_components/fitbit_aria_air/decode.py)
- Machine-readable GATT, algorithm and synthetic vectors: `device-specs/devices/fitbit-aria-air-fb203.yaml`
