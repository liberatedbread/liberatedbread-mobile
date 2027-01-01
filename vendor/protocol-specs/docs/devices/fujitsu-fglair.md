# Fujitsu General FGLair Wi-Fi adapters (Ayla Networks)

> **Status**: Identify-only documentary spec (local control needs an Ayla LAN-mode server and a cloud-fetched key; unverified)
> **Protocol**: WiFi (HTTP on TCP 80 to the module, then HTTP callbacks from the module to the client; AES-256-CBC + HMAC-SHA256 bodies)
> **Manufacturer**: Fujitsu General (module platform: Ayla Networks)
> **Manufacturer Status**: Active. The FGLair line is being replaced by AIRSTAGE Mobile adapters; the FGLair cloud still answers.

## Overview

Fujitsu General's FGLair wireless LAN adapters let the **FGLair** app control
mini-split air conditioners. That covers the UTY-TFSXW1 and UTY-TFSXZ1
retrofit adapters and indoor units with the module built in. The module runs
Ayla Networks' embedded agent, the same platform as HiSense's AEH-W4B1/W4E1
modules, but with its own property set. Fujitsu is moving to **AIRSTAGE
Mobile** adapters, which use a different platform; their setup APs are named
`AP-WH…` / `AP-WJ…`. This spec does not cover them.

The app works through the Ayla cloud, but the module also speaks Ayla's
**LAN mode**. [deiger/AirCon](https://github.com/deiger/AirCon) implements
the local side, and
[rewardone/ayla-iot-unofficial](https://github.com/rewardone/ayla-iot-unofficial)
(the library behind Home Assistant's cloud integration) documents the
Fujitsu properties. Two things keep this spec identify-only:

- **The direction is inverted.** A client does not send commands to the
  module. It registers its own HTTP server with the module. The module then
  calls that server to exchange keys, fetch queued commands and push
  property values.
- **The key comes from the cloud.** Session keys are derived from a per-unit
  **LAN key** that only the Ayla cloud issues, to the FGLair account the unit
  is bound to. It has to be fetched once, while that service still exists.
  After that the unit can be firewalled off the internet.

A client that can run an HTTP listener and holds the key can implement
everything from the spec. Without a stored key, a unit has no local path once
the cloud is gone, except a replacement adapter such as
[Benas09/FujitsuAC](https://github.com/Benas09/FujitsuAC), which talks to the
indoor unit's serial bus directly.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | UTY-TFSXW1 (Ayla model AP-WD1E), UTY-TFSXZ1 (AP-WC1E), built-in modules AP-WA*/WB*/WC*/WF* |
| Chipset | Ayla Networks agent (module vendor not recorded) |
| Radio | Wi-Fi 802.11b/g/n, 2.4 GHz only |
| MAC prefix | Not recorded |
| Category | `climate` |
| Companion app | FGLair (`com.fujitsu.fglair`) |

The Ayla model (`oem_model`) decides which properties a unit has. Type A
(AP-WA1E–WA6E, AP-WC1E–WC4E, AP-WD1E) and type F (AP-WF1E–WF4E) use the
swing flags. Type B (AP-WB1E–WB4E) uses louvre step properties instead and
does not report room temperature.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | FGLair app, by WPS (`wps`) or the adapter's setup AP (`softap_http`), then a one-time cloud fetch of the LAN key (`cloud_account`) |
| Setup AP | `AC-UTY-` plus the adapter's MAC (12 characters, no separators); type F units use `<oem_model>-<MAC>`, such as `AP-WF1E-XXXXXXXXXXXX`. The password is the PIN printed on the adapter's label |
| Passphrase protection | unknown |
| Confidence | medium (vendor manual for the app steps; open-source clients for the key fetch) |

**Stage 1: on Wi-Fi and bound to the account.** This follows Fujitsu's
setting manual. Power the indoor unit and wait at least 60 s, until LED 1
(green) stops flashing and LED 2 (orange) flashes slowly.

- **Button mode (WPS).** In FGLair, sign in, tap **+** and choose Button
  mode. Press the router's WPS button, then hold the adapter's **Setting**
  button for 3 s. LED 2 speeds up, and then both LEDs stay lit. Tap
  Register. When it works, both LEDs flash twice.
- **Manual mode.** In FGLair choose Manual mode. Join the `AC-UTY-…`
  (type F: `AP-WF…`) network using the label's PIN, then pick the home
  network and enter its password. The HTTP exchange the app performs on that
  AP is known from static analysis of the app and is untested on hardware:
  `GET /status.json`, `POST /wifi_scan.json`, `GET /wifi_scan_results.json`,
  `POST /wifi_connect.json`, then `GET /wifi_status.json`. If the first
  request returns 404, the same resources travel over the encrypted LAN
  channel, keyed by an RSA exchange. Which variant FGLair adapters use is
  unknown. The spec has both.

**Stage 2: fetch the LAN key (cloud, once).** Sign in to the regional Ayla
user service (`/users/sign_in.json`). The request carries the FGLair account
email and password, plus the FGLair app's Ayla application id and secret.
Those are embedded in the app; the open-source clients carry them and this
spec does not. Then list the account's devices (`/apiv1/devices.json`) to get
each unit's `dsn`, `oem_model` and `lan_ip`. For each unit, read
`/apiv1/dsns/<dsn>/lan.json`, which returns `lanip_key` and `lanip_key_id`.
Store both and give the unit a DHCP reservation. `python -m aircon discovery
fglair-eu <email> <password>` from deiger/AirCon does all of this and writes
one config file per unit.

**Factory reset.** Hold the adapter's **Setting** button for **10 s**. All
LEDs flash three times together. LED 1 then flashes, and after about 60 s the
adapter is back to "ready for setup". Fujitsu also tells owners to remove the
unit from the FGLair account before a reset, transfer or disposal. A new
owner cannot set up an adapter the previous owner neither removed nor reset.
Nobody has documented whether a reset changes the LAN key. If a key exchange
reports a different `key_id`, fetch the key again.

**Rebinding to a new network.** Remove the unit from the app, reset the
adapter, set it up again, and re-fetch the key and the LAN IP.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | `none` |
| PIN source | `vendor_app`: the LAN key, issued by the Ayla cloud |
| One central at a time | Unknown |
| One bond at a time | No |
| Confidence | medium |

Any LAN host can register with the module. Only a host that holds the LAN key
can finish the key exchange and send commands the module will accept,
because every command is HMAC-signed. No button, window or on-device code is
involved. The key is the only thing that authorises a client.

## Protocol Summary

### 1. Local registration (client → module, TCP 80)

```
POST http://<module>/local_reg.json
{"local_reg": {"ip": "192.168.1.51", "notify": 0, "port": 8888, "uri": "/local_lan"}}
```

The module answers `202 Accepted`. `ip`, `port` and `uri` say where the
client's own HTTP server is. Several clients report that the module will not
call back to an address outside its own subnet. Re-send the same body with
`PUT` about every 10 s as a keep-alive. Send it with `"notify": 1` whenever a
command is waiting.

### 2. Key exchange (module → client)

The module POSTs `<uri>/key_exchange.json` with
`{"key_exchange": {"ver": 1, "proto": 1, "random_1": "…", "time_1": N, "key_id": K}}`.
Check that `key_id` matches the stored `lanip_key_id`. Then answer with
`{"random_2": "<16 alphanumerics>", "time_2": <integer>}`. Both sides derive
two key sets with HMAC-SHA256, keyed by the LAN key string as UTF-8:

```
build_key(m) = HMAC(lan_key, HMAC(lan_key, m) || m)
client→module seed = random_1 || random_2 || time_1 || time_2   (times as decimal text)
module→client seed = random_2 || random_1 || time_2 || time_1
sign_key = build_key(seed || "0"); crypto_key = build_key(seed || "1");
iv = build_key(seed || "2")[0:16]
```

### 3. Encrypted messages

Every body is `{"enc": Base64(AES-256-CBC(zero-padded JSON)), "sign":
Base64(HMAC-SHA256(sign_key, unpadded JSON))}`. Each direction keeps **one
CBC chain** for the whole key exchange. The first message uses the derived
IV. Each later message continues from the previous message's last ciphertext
block.

- The module `GET`s `<uri>/commands.json`. The client answers with one
  encrypted command:
  `{"seq_no": n, "data": {"properties": [{"property": {"base_type": "integer", "name": "operation_mode", "value": 3, "id": "Ab12Cd34"}}]}}`.
  A property read uses `data.cmds[].cmd` with `"method": "GET"` and
  `"resource": "property.json?name=<property>"`.
- The module `POST`s `<uri>/property/datapoint.json` (or `…/datapoint/ack.json`)
  with one encrypted value: `{"seq_no": m, "data": {"name": "adjust_temperature", "value": 240}}`.

### FGLair properties

| Property | Values |
|----------|--------|
| `operation_mode` | 0 off, 1 on (last mode), 2 auto, 3 cool, 4 dry, 5 fan, 6 heat. Power is part of this property. |
| `fan_speed` | 0 quiet, 1 low, 2 medium, 3 high, 4 auto |
| `adjust_temperature` | Set point in 0.1 °C (240 = 24.0 °C), 0.5 °C steps; 16–30 °C in heat, 18–30 °C otherwise |
| `display_temperature` | Room temperature, read-only: °C = raw / 100 − 50 (types A and F) |
| `af_vertical_swing` / `af_horizontal_swing` | 0 / 1 (types A and F) |
| `af_vertical_move_step1` / `af_horizontal_move_step1` | Type B louvres; 3 = swing, 0 = off |
| `economy_mode` | 0 / 1 |
| `device_capabilities` | Bit mask of supported modes, fan speeds and swing axes (cloud) |

See `device-specs/devices/fujitsu-fglair.yaml` for the full spec, including
the cloud endpoints and hosts. Its `protocol_details.ayla_lan.test_vectors`
are built from an invented key and invented randoms, and
`tests/test_fujitsu_fglair_spec.py` recomputes the derived keys, the
chained ciphertexts and the signatures from the rules above.

### Firmware update

Not documented. Ayla modules are normally updated from the cloud. No source
describes a local path.

## References

- [deiger/AirCon](https://github.com/deiger/AirCon) (GPL-3.0), the Ayla LAN-mode server for HiSense and FGLair
- [rewardone/ayla-iot-unofficial](https://github.com/rewardone/ayla-iot-unofficial) (MIT), the Ayla cloud library with the Fujitsu device model
- [Mmodarre/pyfujitsu](https://github.com/Mmodarre/pyfujitsu) (MIT), an earlier FGLair cloud client
- [Home Assistant: Fujitsu FGLair integration](https://www.home-assistant.io/integrations/fujitsu_fglair/) (cloud polling)
- [Benas09/FujitsuAC](https://github.com/Benas09/FujitsuAC) (MIT), an ESP32 replacement adapter
- [Fujitsu UTY-TFSXW1 / UTY-TFSXZ1 Setting Manual (PDF)](https://aclimatconsulting.com/wp-content/uploads/2022/09/uty-tfsxw1_sm_compr.pdf)
