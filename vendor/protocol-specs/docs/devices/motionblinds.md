# Motionblinds Bluetooth Blind Motors

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (AES encrypted, shared key)
> **Manufacturer**: Coulisse B.V. (Motionblinds)
> **Manufacturer Status**: Active

## Overview

Battery motors for roller, honeycomb, roman, venetian, double roller, curtain
and vertical blinds: CMD-03, CM-03, CM-05, CM-45, CM-06 and CM-08. Any BLE
central can drive them. There is no hub, account or cloud, and three timers run
inside the motor.

Eve MotionBlinds, the Matter motors and the Wi-Fi bridges are different
products and are not covered.

**These commands move a blind.** Check that both end limits are set first. A
motor without limits can run too far and break the blind.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised | Name `MOTION_` and the last four hex digits of the address |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Charge the motor over USB-C. This also wakes a new one.
2. Match the four characters on the setup code to the advertised name.
3. Connect, turn on notifications, wait 0.2 seconds, send `set_key`, then ask
   for the status.

**Clear the app connection**: hold the reset/program button for 10 seconds. The
LED lights five times and the blind steps up and down once.

**Full reset**: press the button briefly so that the blind starts stepping, then
hold it for at least 20 seconds. This also deletes the end limits and remotes.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `app_layer` |
| Bonding | `none` |
| Confidence | medium |

The vendor app writes an id for each phone into one of five slots. The open
library skips that step and still controls motors.

## Protocol Summary

| UUID | Use |
|------|-----|
| `d973f2e0-b19e-11e2-9e96-0800200c9a66` | Service |
| `d973f2e1-b19e-11e2-9e96-0800200c9a66` | Messages from the motor (notify) |
| `d973f2e2-b19e-11e2-9e96-0800200c9a66` | Commands (write without response) |

A heated glove uses the same service UUID, so check the name too.

Each command is its bytes, then an 8-byte local timestamp, with PKCS#7 padding
and AES-128-ECB. The key is the same in every motor and app, so it gives no
protection from other people in range.

| Command | Bytes before the timestamp |
|---------|----------------------------|
| Open, close, stop | `03020301`, `03020302`, `03020303` |
| Favorite | `03020306` |
| Position (0 open, 100 closed) | `05020440`, position, `00` |
| Tilt (0 to 180) | `05020420`, `00`, angle |
| Speed (1 to 3) | `0403010a`, speed |
| Status | `03050f02` |

The spec also has timers, clock, user slots, end limits, lock, obstacle
detection, awning sensors and lights. `tests/test_motionblinds_spec.py` checks
the encryption vectors.

## How sure are we?

**Well supported.** The name, service, key, encryption, open, close, stop,
favorite, position, tilt, speed and status. A library that runs in Home
Assistant and the vendor app agree.

**From the vendor app's code only.** Timers, clock, users, limits, soft stop,
obstacle detection, sensors, lights, and every reply other than status and
movement.

**Maybe.**

- Lock probably blocks movement from the app.
- Limit types E and E/D are not explained anywhere. We guess at them.
- The pull-back settings probably make the blind move back a little at each end.
- Timer action 6 is probably the favorite position.
- Which limit bit is the top comes from the app alone.

Nothing here has been run against a motor by this project.

See `device-specs/devices/motionblinds.yaml` for the full spec.

## References

- [LennP/motionblindsble](https://github.com/LennP/motionblindsble)
- [Home Assistant Motionblinds Bluetooth integration](https://www.home-assistant.io/integrations/motionblinds_ble/)
- [CMD-03 Bluetooth support](https://support.motionblinds.com/motionblinds-bluetooth-motor-cmd-03)
- [CMD-03, CM-03, CM-05 and CM-45 manual](https://publications.motionblinds.com/manual_user_motion_cm-03-cm-05-cm-45-cmd-03)
