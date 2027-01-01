# YoLink Local Hub

> **Status**: Spec Available (untested)
> **Protocol**: LAN (HTTP, MQTT)
> **Manufacturer**: YoSmart
> **Manufacturer Status**: Active

## Overview

A hub for YoLink sensors with a documented local interface. Other YoLink hubs need the cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Confidence | medium (not tried here) |

Add the hub in the app once. Copy the client number and secret from Local Network, Integrations, Local API.

## Pairing

A token made from the client number and secret.

## Protocol Summary

`POST http://<hub>:1080/open/yolink/token` gives a token. Send it as a Bearer header with
`{"method":"Home.getDeviceList"}` to `/open/yolink/v2/api`. Each device in the answer has its
own number and token for later requests. Reports arrive over MQTT on port 18080.

## How sure are we?

- **Good:** Paths, ports, topics and the token. The maker documents them.
- **Maybe:** Work without any internet was not checked.
- **Maybe:** The list of supported devices is not complete.
- **Not known:** Which device types the local interface supports.
- **Not known:** The LoRa format of the sensors.

See `device-specs/devices/yolink-local-hub.yaml` for the full spec.
