# Rain Bird Wi-Fi Irrigation Controllers (LNK, LNK2)

> **Status**: Spec Available (unverified)
> **Protocol**: HTTP / HTTPS (JSON-RPC, AES encrypted)
> **Manufacturer**: Rain Bird Corporation
> **Manufacturer Status**: Active

## Overview

Sprinkler controllers with the LNK or LNK2 plug-in Wi-Fi module, or with Wi-Fi
built in: ESP-TM2, ESP-Me, ESP-ME3, ESP-RZXe, ST8x-WiFi, ESP-LXME2, RC2, ARC8
and others. The app talks straight to the module on the home network. The cloud
is needed only for remote use and weather.

**These commands turn on real water.** Always give a run time.

Send one request at a time. The module answers 503 while it is busy.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, once, with the vendor app |
| Method | `softap_http`, or `ble_provisioning` on an LNK2 |
| Setup network | `RAINBIRD` and six characters |
| Passphrase protection | plaintext |
| Confidence | medium |

**Finding it**: broadcast the text `RBD-ANDROID` to UDP port 33667. An answer on
port 33668 means HTTPS. An answer to the sending port means HTTP.

**Factory reset**: hold the module's button for more than 5 seconds. This erases
Wi-Fi and the password. Watering schedules stay.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: a client needs the controller password |
| Security mode | `app_layer` |
| Bonding | `none` |
| Confidence | medium |

After about three wrong passwords the module refuses everyone for about 15
minutes. Never retry a refused password.

## Protocol Summary

`POST /stick` with JSON-RPC 2.0. HTTP on port 80, or HTTPS on 443 with a
self-signed certificate. Try HTTPS first.

The body is SHA-256 of the JSON, a random 16-byte IV, then the JSON encrypted
with AES-256-CBC. The key is SHA-256 of the password.
`tests/test_rain_bird_spec.py` checks a worked example.

Most requests use the method `tunnelSip` with a controller command in hex:

| Data | Use | Answer |
|------|-----|--------|
| `02` | Model and version | `82` |
| `0300` | Zones that exist | `83` |
| `3F00` | Zones that are on | `BF` |
| `3E` | Rain sensor | `BE` |
| `36`, `37` and days | Rain delay | `B6`, `01` |
| `39`, zone, minutes | Water one zone | `01` |
| `38`, program | Run a program | `01` |
| `40` | Stop | `01` |
| `4C` | Everything at once, on newer models | `CC` |

`01` means accepted. `00` means refused, with a reason. Other methods, such as
`getWifiParams`, read the module itself. That one also returns the Wi-Fi
password, so do not log its answer.

## How sure are we?

**Well supported.** Encryption, `/stick`, discovery port, model, zones, rain
sensor, rain delay, running and stopping zones. Two open clients in daily use
and the vendor apps agree.

**Maybe.**

- A lockout is HTTP 420 in the vendor app and 430 in the Python client.
- LNK2 modules use HTTPS from firmware 4.79 on. That is the newer app's rule.
- Adding a zone to the waiting list (`4B`) has two described layouts.
- The value in the test command (`3A`) is probably minutes, not a zone.
- Skipping a zone, statistics and the server address change are from code alone.
- Bluetooth setup and control of an LNK2 are from app code. The Bluetooth name
  contains `RAINBIRD`. Config command 1 joins the Wi-Fi network.
- Newer models send schedules in a longer format; the extra fields are named
  in the spec. Writing a schedule page (command `21`) mirrors the read layout;
  the page map and the per-page fields are in the spec, from the Python client.
- More method names, Bluetooth UUIDs and message numbers come from the vendor
  apps alone. The spec lists them so that they can be tried. Most have no known
  parameters. Queue methods probably start watering.
- Modules probably share one HTTPS private key, so the certificate does not
  prove which module answers.

Nothing here has been run against a controller by this project.

See `device-specs/devices/rain-bird.yaml` for the full spec.

## References

- [allenporter/pyrainbird](https://github.com/allenporter/pyrainbird/tree/c30199e282493ad3a85a0c283080518811decf54)
- [chundla/homebridge-rainbird-local](https://github.com/chundla/homebridge-rainbird-local/tree/3813281887f278595a1d6683f4405fddcfdd192f)
- [Home Assistant Rain Bird integration](https://www.home-assistant.io/integrations/rainbird/)
- [Rain Bird LNK2 WiFi module user guide](https://wifi.rainbird.com/articles/lnk2-wifi-module-user-guide/)
