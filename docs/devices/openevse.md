# OpenEVSE / EmonEVSE Charging Station

> **Status**: Spec Available (unverified) — active; open by design
> **Protocol**: WiFi
> **Manufacturer**: OpenEVSE LLC (with OpenEnergyMonitor)
> **Manufacturer Status**: Active

## Overview

An open-source EV charging station: an ESP32 Wi-Fi gateway wraps a controller that speaks the RAPI serial protocol. Everything is local and open — no cloud.

## Protocol Summary

HTTP API (`/status`, `/config`, `/override`) + WebSocket + MQTT (`openevse-xxxx/...`), optional OCPP. `/status` and MQTT `amp` are milliamps: divide by 1000 for A (32120 mA = 32.12 A). Resume uses `POST /override` with `{"state":"active"}` and retains the override rather than clearing it. The controller RAPI serial protocol underneath sets current (`$SC`), pause/resume (`$FS`/`$FE`), etc.

## Control safety

`set_current` and generic `POST /override` are advanced controls because they set the mains current. `resume` is an ordinary command, but it can start EV charging. `pause` remains an ordinary safe-stop control and sends the API-documented force-stop body `{"state":"disabled"}`.

Clamp requested current to the lower of the installation's approved continuous-current limit and the device's configured or rated capacity; the 48 A family maximum is not an installation rating. After every `POST /override`, require `GET /override` or `GET /status` readback and check the resulting state and current before reporting success or retrying. HTTP 200 alone is not confirmation.

See `device-specs/devices/openevse.yaml` for the full machine-readable spec.

## References

- <https://github.com/OpenEVSE/openevse_esp32_firmware>
- <https://openevse.stoplight.io/docs/openevse-wifi-v4/>
- <https://github.com/lincomatic/open_evse/blob/master/firmware/open_evse/rapi_proc.h>
