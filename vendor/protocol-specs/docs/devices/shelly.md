# Shelly relays, rollers, lights and meters

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi. Gen1: HTTP REST, CoIoT (CoAP), MQTT. Gen2 and later: JSON-RPC over HTTP, WebSocket, MQTT and Bluetooth
> **Integration**: Local control, no account needed
> **Manufacturer**: Shelly Europe (formerly Allterco Robotics)
> **Manufacturer Status**: Active

## Overview

Shelly publishes its local API. It works without an account and without the
internet. The full contract is in
[`shelly.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/shelly.yaml).

There are two APIs. Ask any Shelly which one it speaks:

```bash
curl http://192.168.1.50/shelly
```

This never needs a password. If the reply has a `gen` field, it is Gen2 or
later. If not, it is Gen1.

| | Gen1 (`SHxx`) | Gen2, 3, 4 (`SN`, `SP`, `SA`, `S3`, `S4`) |
|---|---|---|
| Turn on | `GET /relay/0?turn=on` | `GET /rpc/Switch.Set?id=0&on=true` |
| Turn off | `GET /relay/0?turn=off` | `GET /rpc/Switch.Set?id=0&on=false` |
| Read one | `GET /relay/0` | `GET /rpc/Switch.GetStatus?id=0` |
| Read all | `GET /status` | `GET /rpc/Shelly.GetStatus` |
| Live updates | CoIoT, UDP 5683, or MQTT | WebSocket `ws://<address>/rpc`, or MQTT |
| Password | HTTP Basic, user name of your choice | SHA-256 digest, user name `admin` |

## Setup

1. Power the device. It opens a Wi-Fi network named `shelly<model>-<id>` with no password.
2. Join it and open the gateway address in a browser. The spec lists it.
3. Enter your home Wi-Fi details there, or send the Wi-Fi command from the spec.

The setup network is open and plain HTTP, so someone close by could read the
Wi-Fi password while you type it in.

## Factory reset

- **Gen1 with a wall switch:** cut and restore power. Within one minute flip the switch on and off five times. The owner can turn this off in the settings.
- **Shelly 2.5:** hold the button 10 seconds. Five seconds only turns on the access point.
- **Gen2 and later:** `POST /rpc/Shelly.FactoryReset`. This erases everything.

## Units to watch

Gen1 counts energy in **watt-minutes** under `/meter` and in `/status`, and the
count goes back to 0 after a restart. Divide by 60 for Wh. The EM and 3EM
channels (`/emeter/<n>`) and all Gen2+ devices use Wh.

## Gen2+ password

The scheme is SHA-256 digest. The realm is the device id. The hash of the
request differs by channel: HTTP uses the method and path, while WebSocket and
RPC frames use the fixed text `dummy_method:dummy_uri`. Firmware 2.0.0 changed
the nonce from a number to base64 text. The spec has a worked example.

## Rollers

`/roller/0?go=open`, `close`, `stop` and `to_pos&roller_pos=<percent>` work in
roller mode on Gen1. They start a motor, so check the path is clear. Positions
need a calibrated roller.

## How sure are we?

- **Well supported:** everything taken from the vendor's own API pages: discovery, relays, lights, Gen1 rollers, meters, RPC frames, digest and the Bluetooth RPC service. None of it was run on a device by us.
- **Fuzzy:** the Bluetooth advertisement layout, which comes from one open-source client.
- **Missing:** button timings for most models.

## References

- [Gen1 API reference](https://shelly-api-docs.shelly.cloud/gen1/)
- [Gen2+ API reference](https://shelly-api-docs.shelly.cloud/gen2/)
- [aioshelly](https://github.com/home-assistant-libs/aioshelly)
