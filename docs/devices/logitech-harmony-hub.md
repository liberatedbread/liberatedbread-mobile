# Logitech Harmony Hub

> **Status**: Abandoned — Logitech ended Harmony manufacturing April 2021
> **Protocol**: WiFi
> **Manufacturer**: Logitech
> **Manufacturer Status**: Abandoned

## Overview

Logitech's IR/Bluetooth/IP universal-remote bridge. Logitech stopped making Harmony in 2021, but local control survives the cloud entirely.

## Protocol Summary

A local WebSocket API on TCP 8088; a one-time HTTP POST to port 8088 returns the `remoteId`, then JSON requests start/stop activities and send device commands. Idle sockets close after ~60s. SSDP search target `urn:myharmony-com:device:harmony:1`.

See `device-specs/devices/logitech-harmony-hub.yaml` for the full machine-readable spec.

## Finding a hub the way Logitech's app does

The app sends a UDP broadcast to port 5224 and listens on TCP port 5446. Each hub then connects back and
sends its facts as `key:value;key:value`. The broadcast is four lines: `_logitech-reverse-bonjour._tcp.local.`, `5446`, the phone's address and `string`.

The app can also set up Wi-Fi over Bluetooth Classic. It sends JSON after a short header. The spec has the layout.

## References

- <https://github.com/ehendrix23/aioharmony>
- <https://github.com/JordanMartin/harmonyhub-api>
- <https://www.home-assistant.io/blog/2018/12/17/logitech-harmony-removes-local-api/>
