# BlissLights Sky Lite Evolve (exact Tuya product)

> **Status**: Identify-only spec; untested by this project
> **Protocol**: Tuya LAN 3.5 over Wi-Fi, after account-assisted provisioning
> **Manufacturer**: BlissLights LLC
> **Manufacturer Status**: Active; BlissHome backend/app preservation is at risk

## Overview

Sky Lite Evolve is a different controller generation from the legacy Sky Lite
2.0. It uses **BlissHome**, Tuya Wi-Fi + BLE provisioning and Tuya's encrypted
LAN protocol—not the legacy Telink GATT session.

The machine-readable spec is
`device-specs/devices/blisslights-sky-lite-evolve.yaml`. It adds only an exact
product discovery rule and product-specific datapoint contract. The in-repository
`tuya-generic-device` spec is **discovery-only** and has no control surface;
the verified external **tinytuya/tuya-local** implementations are the protocol
3.5 transport/session references. This repository ships no protocol-3.5 session
handler or owner credential store, so integration remains `identify_only`.

Third-party tuya-local contributors supplied live DP mappings and report all
functions working with **protocol 3.5**. Those reports are not project hardware
validation. Fresh offline provisioning is unproven.

## Exact support boundary

| Property | Validated mapping |
|----------|-------------------|
| Product ID / discovery `productKey` | `jteg9ktrhbxtiicz` |
| Manufacturer / model | BlissLights Sky Lite Evolve |
| Model ID in tuya-local | `SKY-EVOLVE-B-RCW8` |
| Local protocol | Tuya 3.5, TCP 6668 after credential export |
| Discovery | Ordinary Tuya UDP 6667 response with exact `productKey` match |

The vendor manual names `SKY-EVOLVE-B-RCWB` and `SKY-EVOLVE-G-RCWB`. It is
linked below as an owner reference, **not** as proof that those revisions use
this product ID. Whether `RCW8` is a revision or source-label discrepancy is
unresolved. Check every unit's own productKey.

Do not claim support for another Evolve product ID, RCWB without the exact
productKey, Cloud, Radia, Ember, Velarus, Oblivia, H2Orb, or any other
BlissHome/Tuya product. Sharing an upstream `galaxy_projector_light.yaml` file
with other brands does not broaden this BlissLights spec.

## Initial Setup and credentials

The evidence-backed route is **provision first, export owner credentials, then
control locally**:

1. Confirm product ID `jteg9ktrhbxtiicz` before changing configuration.
2. If needed, provision through the documented BlissHome account flow on a
   2.4 GHz network. Hold the inline cord button until the projector flashes to
   enter pairing mode; the manual gives no fixed hold duration.
3. Through owner-authorized Tuya/tuya-local tooling, privately export the
   **device ID, current local key, product ID and DP schema**. Obtain the LAN
   IP/hostname from discovery or the router.
4. Configure a dedicated client explicitly for protocol **3.5** and the exact
   `galaxy_projector_light` mapping. Start with a read-only DP query and validate
   response types/ranges.
5. Only after local reads work, test continued local operation with WAN blocked
   if desired. That last step is third-party-supported but not repeated here.

Fresh offline provisioning, first-time account-free key issuance and a fresh
logged-out BlissHome panel are **not established**. A device ID, local key,
account/API token, QR share, IP address or household network detail must never
be committed or posted in diagnostics.

### Pairing and rebinding

The local key is an application-layer credential, not an OS Bluetooth PIN.
Re-pairing rotates it: export the new value rather than replaying stale keys.
Close BlissHome and other local Tuya clients before connecting; one may hold the
single local connection. A phone retaining cloud access does not prove that its
LAN connection is available.

A router/SSID change requires the vendor provisioning flow again. Hold the
inline button into pairing mode, provision on the new 2.4 GHz network, then
re-export the local key and rediscover the IP. The local DP client cannot update
Wi-Fi credentials itself.

### Factory reset

A full factory reset is **unknown**. Pairing mode and local-key rotation do not
prove that all settings were erased. App-side removal is not asserted to be a
hardware reset. Preserve credentials and accept key rotation before any
re-pairing; do not use a guessed reset as connection troubleshooting.

## Discovery and identity

Listen for the ordinary Tuya UDP 6667 discovery response. Use the
discovery-only `tuya-generic-device` contract for platform discovery and
fallback selection, then require:

```text
json:productKey == "jteg9ktrhbxtiicz"
```

A Tuya response without that exact match is only a generic platform device.
`gwId`/device ID is the stable unit key but private owner data; IP is only the
current display/connection address. TCP 6668 is the control port for an already
authorized protocol-3.5 client, not an unauthenticated identification oracle.

## Local datapoint mapping

The following is the exact `jteg9ktrhbxtiicz` mapping from pinned tuya-local.
It is a contract for a dedicated Tuya handler, not a set of generic executable
entities in this repository.

| DP | Type / range | Meaning |
|----|--------------|---------|
| 20 | Boolean | Globe/nebula light switch |
| 52 | Boolean: `false` → white, `true` → hs | Globe color mode |
| 24 | Six-byte hex: `hue_u16be`, `saturation_u16be`, `value_u16be` | Globe HSV; hue 0–360, saturation 0–1000, value **10–1000** |
| 26 | Integer 0–86400 seconds | Timer |
| 53 | Boolean | Laser switch |
| 54 | Integer 10–1000 raw | Laser brightness |
| 51 | `scene`, `manual`, `music` | Laser effect |
| 60 | Boolean | Laser movement switch |
| 62 | Integer 0–100 percent | Laser movement speed |
| 58 | Base64 `AAA=`, `AAE=`, `AAI=`, `AAM=` | Cosmos, Sky, Space, Ocean themes |
| 42 | Optional hex | Music-sync value; opaque, no safe generic write schema |

For DP 24, reject any value that is not exactly six decoded bytes or violates a
component range. For example, `016803e803e8` is hue 360, saturation 1000 and
value 1000. The value minimum is 10, not zero.

Theme options decode as two-byte big-endian IDs: `AAA=` → `0000`, `AAE=` →
`0001`, `AAI=` → `0002`, `AAM=` → `0003`. Upstream also exposes hidden raw
base64 text for diagnostics; arbitrary base64 is not a validated theme write.
DP 42 is recorded because the exact mapping contains it, but its payload
semantics are not invented.

## Local and firmware boundaries

The in-repository generic Tuya spec is used only for its discovery contract.
The pinned **tuya-local** implementation, together with **tinytuya**, is the
verified external reference for 0x55aa control framing, protocol-3.5 session
negotiation and DP query/set mechanics. This spec restates none of those
transport algorithms. Owner inputs remain device ID, local key and LAN
IP/hostname.

No model-specific firmware image, safe target selection, rollback or recovery
path is established. This spec declares **no firmware upload or OTA action**.

## Verification and references

`python -m pytest -q scripts/test_blisslights_specs.py` checks the exact product
gate, DP set, synthetic DP 24/theme vectors and negative ranges/themes without
using a real Tuya credential or frame.

- [Evolve vendor manual for RCWB models](https://cdn.shopify.com/s/files/1/0336/3763/0092/files/EVOLVE_MULTI_C_additional_languages.pdf?v=1726783836)
- [BlissHome app instructions](https://blisslights.com/pages/blisshome-app)
- [Exact pinned tuya-local product mapping](https://github.com/make-all/tuya-local/blob/8a0d8a247dc29201a52c53473c46740800cad278/custom_components/tuya_local/devices/galaxy_projector_light.yaml)
- [Live DP mapping and merge discussion](https://github.com/make-all/tuya-local/issues/1507)
- [Third-party protocol 3.5 local-control report](https://github.com/make-all/tuya-local/issues/2800)
- [Pinned owner credential-export guide](https://github.com/make-all/tuya-local/blob/8a0d8a247dc29201a52c53473c46740800cad278/DEVICE_DETAILS.md)
