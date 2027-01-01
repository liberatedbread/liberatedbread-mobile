# ISEO Argo smart locks

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: ISEO Serrature
> **Manufacturer Status**: Active

## Overview

Battery door locks and cylinders that open with cards, codes and phones. Everything runs over
Bluetooth. The door state can be read from the advertisement without connecting. Opening needs a
client that was added once with the lock's Master Card.

!!! warning "Do not poll the user list"
    The author of the open-source client saw an x1R Smart hang for good after weeks of reading its
    user list every ten minutes. Taking the batteries out was the only cure.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

**Factory reset**: The log has a line for a return to factory state, so a reset exists. The steps are not recorded here.

## Pairing

Pairing required: Yes. Security mode: `app_layer`. No Bluetooth bond. The lock knows a client by the key used in the handshake, and refuses one that is not in its list.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `00001000-d102-11e1-9b23-00025b00a6a6` | Lock link | service |
| `00000001-0000-1000-8000-00805f9b34fb` | Lock to phone | notify |
| `00000002-0000-1000-8000-00805f9b34fb` | Phone to lock | write without response |

### Layers

1. SLIP framing (`c0` at both ends).
2. A session frame with AES-128-CBC and a CBC-MAC, set up by ECDH on SECP224R1.
3. A command frame that starts `a6 6a` and ends in a rotating checksum.

The YAML gives every step, both fixed start keys and a worked frame.

See `device-specs/devices/iseo-argo-ble.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the advertisement marker, door and mode bits, and the whole session (a published client opens an x1R Smart with them)
- **Well supported**: the checksums, the key derivation and the open command
- **Maybe**: the battery number: the client's own document says 0 to 7, its newer code says it is a list of states
- **Maybe**: everything on models other than the x1R Smart
- **Maybe**: the length of the reserved part in an answer: document says 4 bytes, the code skips 3
- **Unknown**: Factory reset steps.
- **Unknown**: How a guest key from the Argo Guest app works.
- **Unknown**: The two meanings given for the battery number.
- **Not tested**: none of this was run on a device by this project.

## References

- [FezVrasta/iseo-argo-ble](https://github.com/FezVrasta/iseo-argo-ble)
- [x1R Smart user manual](https://app.iseo.com/file/ARGO/en/manual/x1R%20Smart_User%20Manual_EN_04_20210714.pdf)
