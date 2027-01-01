# OpenEVSE / EmonEVSE Charging Station

> **Status**: Spec Available (unverified) — active; open by design
> **Protocol**: WiFi
> **Manufacturer**: OpenEVSE LLC (with OpenEnergyMonitor)
> **Manufacturer Status**: Active

## Overview

An open-source EV charging station: an ESP32 Wi-Fi gateway wraps a controller that speaks the RAPI serial protocol. Everything is local and open — no cloud.

## Protocol Summary

HTTP API (`/status`, `/config`, `/override`) + WebSocket + MQTT (`openevse-xxxx/...`), optional OCPP. `/status` and MQTT `amp` are milliamps: divide by 1000 for A (32120 mA = 32.12 A). Resume uses `POST /override` with `{"state":"active"}` and retains the override rather than clearing it. The controller RAPI serial protocol underneath sets current (`$SC`), pause/resume (`$FS`/`$FE`), etc.

The API also covers claims (`/claims`), charge limits (`/limit`), schedules (`/schedule`) and `/restart`; `/boost` exists only in the 6.x prereleases. `/ws` pushes only the status fields that changed. `DELETE /override` (`clear_override`) clears the override.

## Access control

The local API is open until the owner sets a login. Set both a username and a password: older firmware leaves the API open whenever the username is blank, so a password alone gives no protection.

On firmware without upstream's WebSocket-auth fix, the login does not cover `/ws`, `/evse/console` or `/debug/console`. Anyone on the LAN can then read status, controller serial traffic, debug logs and RFID card UIDs at enrolment. Which release carries the fix is not established; treat v5.1.5 and earlier as exposed.

## Setup and reset

A new station hosts a Wi-Fi network named `OpenEVSE_XXXX` (default password `openevse`) and opens its setup page as a captive portal. Holding the unit's button for about 5 seconds reopens that network; it is not a factory reset and erases nothing by itself. The web UI has a factory reset that erases all settings and Wi-Fi credentials. The button also has a factory-reset outcome, but its hold time is not established. None of this has been replayed by this project.

## Control safety

`set_current` and generic `POST /override` are advanced controls because they set the mains current. `resume` is an ordinary command, but it can start EV charging. `pause` remains an ordinary safe-stop control and sends the API-documented force-stop body `{"state":"disabled"}`. `clear_override` is not a stop: it returns control to the schedule, other claims or the default state, and may start charging. Setting a claim with `POST /claims/{client}` is advanced for the same reason as `POST /override`.

Clamp requested current to the lower of the installation's approved continuous-current limit and the device's configured or rated capacity; the 48 A family maximum is not an installation rating. After every write to `/override`, require `GET /override` or `GET /status` readback and check the resulting state and current before reporting success or retrying. HTTP 200 alone is not confirmation.

See `device-specs/devices/openevse.yaml` for the full machine-readable spec.

## References

- <https://github.com/OpenEVSE/openevse_esp32_firmware>
- <https://openevse.stoplight.io/docs/openevse-wifi-v4/>
- <https://github.com/lincomatic/open_evse/blob/master/firmware/open_evse/rapi_proc.h>
