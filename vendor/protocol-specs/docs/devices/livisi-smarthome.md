# LIVISI SmartHome Controller (SHC 1 / SHC 2)

> **Status**: Spec Available (from public sources; not replayed against hardware)
> **Protocol**: LAN: HTTP on port 8080 (OAuth2 bearer token) plus a WebSocket event stream
> **Manufacturer**: LIVISI GmbH (formerly innogy SmartHome / RWE SmartHome)
> **Manufacturer Status**: Shutdown. Cloud services retired 2024-03-01

## Overview

The LIVISI SmartHome Controller (SHC) is the hub of the German smart-home
system first sold as RWE SmartHome and then as innogy SmartHome. It drives
LIVISI's own 868 MHz radio devices: plugs, in-wall switches, dimmers and
shutter actuators, radiator and wall thermostats, contacts, motion and smoke
detectors, remotes and sirens.

[heise reported on 2022-03-01](https://www.heise.de/news/Abschaltung-im-Maerz-2024-Smart-Home-Plattform-Livsi-wird-eingestellt-6529050.html)
that LIVISI would end its services on **2024-03-01**, and
[the servers went off that day](https://www.digitalzimmer.de/artikel/news/livisi-stellt-betrieb-seiner-server-endgueltig-ein/).
Before then LIVISI shipped **Local SmartHome**, available for every controller
from 2022-09-26. It is a local web app plus a local copy of the cloud API that
runs on the controller. It is now the only way in.

Unlike the [devolo](devolo-home-control.md) estate, the child devices are
proprietary radio, not Z-Wave or Zigbee, so they cannot move to another
controller. The rescue is keeping the SHC itself usable, and its local API
already makes that possible.

## What died, what still works

| Function | State after 2024-03-01 |
|---|---|
| LIVISI account, app login, cloud backup | Gone; LIVISI said the data was deleted |
| Remote access, push notifications, Alexa / Google / IFTTT | Gone |
| Local web app on the controller (`http://<controller>/`) | **Works**. Device teaching, rules and settings |
| Rules and schedules on the controller | **Run locally** |
| Local SmartHome API (port 8080 + WebSocket) | **Works**. openHAB, Home Assistant and ioBroker use it |

## Generations

| | SHC 1 ("Classic") | SHC 2 |
|---|---|---|
| Device type in `GET /device` | `SHC` | `SHCA` |
| `controllerType` in `GET /status` | `Classic` | `Avatar` |
| Local SmartHome minimum firmware | 1.914-3.1.1043.0 (via 1.913-3.0.1008.0) | 8.17-1.2.39.443 (via 8.17-1.1.36.426) |
| Default local-web-app password | Digits after "SN" on the underside label | Characters after "PIN:" on the label |
| Host name (vendor how-to) | `SMARTHOME01` | `SHCONTROLLER01` |
| Event WebSocket | `ws://<host>:8080/events?token=…` | `ws://<host>:9090/events?token=…` |
| `GET /status` shape | flat | gateway facts under `gateway` |
| `GET /device/{id}/state` | wrapped in `{"state": …}` | bare map |
| Room setpoint property | `pointTemperature` | `setpointTemperature` |
| Button confirmation at first setup | From software 3.1.1056.0; five-minute recovery window on 3.1.1111.0 | Present in the analyzed 1.2.44.498 accountless flow; no hold timing established |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired`: Ethernet, then the controller's local web app. SHC 2 can also join Wi-Fi over Bluetooth LE (`ble_provisioning`) |
| Passphrase protection | Ethernet: no Wi-Fi password involved. SHC 2 over Bluetooth LE: plaintext |
| Confidence | Initialized API: public clients/docs; accountless lifecycle: static evidence on two exact versions, no hardware |

### Initialized controller and normal token login

The established local API route is unchanged. Wire the controller, reserve its
DHCP address, and check the Local SmartHome minimum in the generation table.
Open `http://<address>/`, use the label default when the local web app asks,
set the owner’s **local password**, and accept the terms. Password rules: at
least 10 characters, with upper case, lower case, a digit and a special
character, and no `?`. These minimums do not by themselves prove the
accountless first-time route below on another firmware version.

A client then logs in as the fixed user **`admin`**:

```http
POST /auth/token HTTP/1.1
Host: 192.168.1.50:8080
Authorization: Basic Y2xpZW50SWQ6Y2xpZW50UGFzcw==
Content-Type: application/json

{"username":"admin","password":"<local password>","grant_type":"password"}
```

The Basic header is the fixed OAuth client `clientId:clientPass`, not an owner
secret. The reply's `access_token` goes into `Authorization: Bearer …` on every
later request. It expires: on `errorcode` 2007, log in again and retry once.
This broader normal setup requires only `access_token`; `refresh_token` and
`expires_in` are established only on the two held versions below and remain
unknown on other firmware. Classic signs and validates JWTs locally with
**RSA/SHA-256**. SHC 2 validates signature, expiry and issuer locally, but its
production signing algorithm and key provenance/storage remain unresolved.
Examples here and in the YAML use opaque synthetic placeholders and imply no
SHC 2 algorithm.

### Accountless first-time setup on the analyzed versions only

Static firmware/local-web-app evidence supports the following route only on
**Classic 3.1.1111.0** and **SHC 2 `shca-core` 1.2.44.498**. Do not backport it
to arbitrary older firmware. No fresh-unit physical cold boot was tested.

**Cold-boot caveat:** a fresh Classic can attempt NTP/system-time validation,
connectivity and mandatory-update retries, initial registration, and possible
master-key retrieval before starting the local listener. Its local-only flag is
not proof that the UI/API becomes reachable with WAN/DNS unavailable. SHC 2
cold-boot timing is likewise unverified. “No cloud account in this sequence”
is therefore **not a WAN-less cold-boot guarantee**.

1. Confirm the exact version and open the controller-served web app if it
   becomes reachable.
2. Perform the **physical confirmation** requested by that app. No additional
   button-hold timing is asserted.
3. Change the label default to a new local admin password.
4. Run the password grant above. Store its `access_token` response field as
   **`pre_tac_access_token`**: it is restricted, not the final full-admin
   credential. Retain the returned `refresh_token` as well.
5. Initialize locally using the `pre_tac_bearer` scheme, whose header is
   `Authorization: Bearer {pre_tac_access_token}`:

   ```http
   POST /user/initializeshc HTTP/1.1
   Host: 192.168.1.50:8080
   Authorization: Bearer <pre_tac_access_token>
   Content-Type: application/json

   {"tacAccepted":true}
   ```

6. Wait **12 seconds** before refreshing, matching both analyzed local UI
   bundles. This is a reported initialize-to-refresh settling interval; whether
   hardware requires it is unverified.
7. Refresh locally before ordinary API use:

   ```http
   POST /auth/token HTTP/1.1
   Host: 192.168.1.50:8080
   Authorization: Basic Y2xpZW50SWQ6Y2xpZW50UGFzcw==
   Content-Type: application/json

   {"refresh_token":"<pre-T&C refresh token>","grant_type":"refresh_token"}
   ```

8. The refresh response supplies the final **`access_token`** with full-admin
   authorization. Use it—not `pre_tac_access_token`—for the normal API and
   event stream. Classic performs accountless initialization without a backend
   request; SHC 2 skips its backend relationship request in this mode.

A **registered SHC 2 with local access disabled rejects this password grant**.
No bypass is documented, and the spec does not expose a generic runtime
local-access enable/disable control.

### Password recovery is not factory reset

On those same held versions, lost-password recovery is local and physically
gated. Classic opens a **five-minute** recovery window; the local flow starts
and polls it before the reset request. SHC 2 can recreate its default local
user and invalidate old tokens during recovery. The reset body carries
`oldPassword` and `newPassword`, but the exact already-initialized old-password
behavior was not exercised and no credential example is supplied. These facts
do not establish any button-hold timing, and the Classic window must not be
copied to SHC 2.

### Factory reset

**Do not reset a working controller casually.** A reset deletes the settings,
and the cloud copy that used to restore them is gone. A reset SHC 1 may also
not reach its local web app again, because a fresh one attempts an update and
a registration with the vendor's servers first. Neither procedure below has
been tested by this project.

- **SHC 1** (vendor manual): unplug the controller. Hold the **left button**
  below the display while plugging it back in, and keep holding for
  10 seconds. The display shows `RESET`; the restart takes up to 2 minutes.
- **SHC 2** (static analysis of `shca-core` 1.2.44.498): hold the button for at
  least 10 seconds while the controller starts. The firmware does not say
  which button it means.

### Wi-Fi over Bluetooth LE (SHC 2 only)

The vendor app could put an SHC 2 on Wi-Fi without a cable. This is reported
from static analysis and has not been run. The controller advertises as `SHH `
plus its 20-character serial. The service is
`fe290000-4ea9-4524-95eb-fbc005aaa7a5`, and only the first group changes
between characteristics:

| Characteristic | Use |
|---|---|
| `fe290001` | Client name, written first |
| `fe290002` | Status notifications; byte 1 is 0 idle, 1 in progress, 2 success, 3 failed |
| `fe290003` | Network name |
| `fe290004` | Network password (skip for an open network) |
| `fe290005` | `wep`, `wpa` or `wpa2` (skip for an open network) |
| `fe290006` | One byte: 0 disconnect, 1 connect |
| `fe290008` | Write 1 to rescan for networks |
| `fe290009` | End the Bluetooth session |

Write 0 to `fe290006`, wait one second, write the network name, password and
security type, then write 1 to `fe290006` and wait for status 2. The app sends
the password as plain text. Bluetooth carries only the Wi-Fi details, so the
local web app setup above still has to follow. The scan-result layout is in the
YAML.

**Everything is plain HTTP.** The password and token cross the LAN in clear.
Keep the controller on a trusted network, and use a VPN rather than a port
forward for remote access.

## Control

Every write is `POST /action` with an action object. The target is a
**capability** id, found by listing `GET /capability` and joining on
`device: "/device/<id>"`:

```json
{"type":"SetState","namespace":"core.RWE",
 "target":"/capability/0123456789abcdef0123456789abcdef",
 "params":{"onState":{"type":"Constant","value":true}}}
```

| Capability type | Property / action | Values |
|---|---|---|
| SwitchActuator | `onState` | true / false |
| DimmerActuator | `dimLevel` | 0–100 % |
| RollerShutterActuator | `shutterLevel`; `StartRamp` (`rampDirection` RampUp/RampDown), `StopRamp`, namespace `CosipDevices.RWE` | 0–100 % |
| ThermostatActuator | `pointTemperature`; `operationMode` | 6–30 °C; `Auto` / `Manu` |
| RoomSetpoint (VRCC) | `setpointTemperature` (SHC 2) / `pointTemperature` (SHC 1) | 6–30 °C |
| BooleanStateActuator | `value` | true / false |
| SirenActuator | `activeChannel` | None / Alarm / Notification / Feedback |

A successful write answers `{"resultCode":"Success"}`. The new state arrives
on the WebSocket as a `StateChanged` event whose `properties` carry the same
names, flat. Reading one capability (`GET /capability/{id}/state`) returns
`{"<property>": {"value": …, "lastChanged": …}}`.

Event frames may be interleaved with `{"hbeat":"pong"}`, the answer to an
optional `{"hbeat":"ping"}` heartbeat. It has no `type`; skip it.

The device and capability lists are JSON **arrays**, so the spec's
`instances` mechanism cannot enumerate them yet. The spec declares the full
command set but binds entities only for controller-level readings.

## Finding the controller

An SHC 2 on `shca-core` 1.2.44.498 advertises itself over SSDP as
`urn:schemas-upnp-org:device:Basic:1` at every start. Many other devices use
that type, so fetch the description document and accept it only when the UDN
starts with `uuid:15e43877-be54-4524-940b-`. This comes from static analysis
and has not been captured on a network. No announcement is known for the SHC 1;
enter its address by hand.

## Firmware updates

The cloud that served updates is gone. Both generations can also take an update
from a USB stick, and community mirrors hold packages: OS 1.914 with app
3.1.1111.0 for the SHC 1, and app 1.2.44.498 for the SHC 2. No SHC 2 OS package
is known. This is untested here and can brick the controller: no restore has
been demonstrated, and one community report describes an SHC 1 stuck on
`UPDATING`.

## Remaining unknowns

- Actual token lifetime and SHC 2's production JWT algorithm and key
  provenance/storage.
- `controllerType` at the top level of `/status` on SHC 2. openHAB's fixture
  shows only `gateway`, but the planbnet library picks the SHC 2 event port
  from a top-level `Avatar`, so it is almost certainly there. The
  `SHC`/`SHCA` device type remains the fallback.
- The namespace for a shutter `SetState`: `CosipDevices.RWE` (planbnet) or
  `core.RWE` (openHAB).
- WAN-less physical cold boot on the two held versions, especially Classic's
  NTP/update/registration/master-key sequence, and accountless behavior on any
  other firmware.
- Physical button identity/hold timing for setup or recovery. The five-minute
  Classic recovery window and SHC 2 token invalidation are established only on
  the held versions.
- Factory reset: which button the SHC 2 means, and exactly what survives a
  reset.
- Whether the SHC 2 requires an encrypted Bluetooth link for Wi-Fi setup.
- A network capture of the SHC 2 SSDP announcement, including the port of its
  description document.
- Whether either controller enforces firmware signatures.
- LIVISI GmbH's status. It was registered 2018-12-11 at Amtsgericht Essen
  (HRB 29622). A register aggregator shows that entry deleted with a later
  Munich record, which looks like a seat move but is unconfirmed. No source
  was found for an insolvency or liquidation.

## References

- [openHAB LIVISI SmartHome binding](https://www.openhab.org/addons/bindings/livisismarthome/) and [its source](https://github.com/openhab/openhab-addons/tree/main/bundles/org.openhab.binding.livisismarthome)
- [planbnet/livisi (Python library)](https://github.com/planbnet/livisi) and [planbnet/livisi_unofficial (HA custom integration)](https://github.com/planbnet/livisi_unofficial)
- [Home Assistant LIVISI integration](https://www.home-assistant.io/integrations/livisi/). Still in core as of 2026-10-25
- [Local SmartHome info thread, official post of 2022-09-30 (preserved)](https://lsh.community/forum/thread/4551-infos-zum-lokalen-smarthome/)
- [Local SmartHome how-to / FAQ (preserved)](https://lsh.community/lsh-howto-en/)
- [heise, 2022-03-01: shutdown announced for 2024-03-01](https://www.heise.de/news/Abschaltung-im-Maerz-2024-Smart-Home-Plattform-Livsi-wird-eingestellt-6529050.html)
- [digitalzimmer, 2024-03-01: servers switched off](https://www.digitalzimmer.de/artikel/news/livisi-stellt-betrieb-seiner-server-endgueltig-ein/)

Machine-readable spec: `device-specs/devices/livisi-smarthome.yaml`
