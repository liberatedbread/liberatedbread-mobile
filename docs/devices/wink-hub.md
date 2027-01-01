# Wink Hub and Wink Hub 2

> **Status**: Spec Available, untested against hardware
> **Protocol**: HTTPS with JSON on the local network (probably port 8888). Hub 2 setup over Bluetooth
> **Integration**: Identify-only. Local control needs a token from Wink's cloud
> **Manufacturer**: Wink Labs (originally Quirky)
> **Manufacturer Status**: Unsupported. We did not check whether the cloud still answers

## Overview

The hubs have a local API, but each call needs a token that only Wink's cloud
can make. Without a working Wink account you can find a stock hub, but not
control it. The contract is in
[`wink-hub.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/wink-hub.yaml).

!!! warning "Do not reset the hub"

    Setup ends with a claim code from the cloud. If Wink is gone, a hub that was
    reset cannot be used again.

## What you can do

- **You can still log in to Wink:** make a local token now and save it. Then block the hub's internet access and see how long the token works. Nobody has reported that yet.
- **You cannot log in:** move your devices to another hub. Z-Wave devices must be excluded and added again. Zigbee devices must be reset and paired again.
- **You have a rooted first-generation hub on firmware 2.66:** the community project [wink-mqtt](https://github.com/danielolson13/wink-mqtt) controls its radios over local MQTT.

## Find it

Send an SSDP search for one of these:

- `urn:wink-com:service:fasterLights:1` (probably the first hub)
- `urn:wink-com:service:fasterLights:2` (probably Hub 2)
- `urn:wink-com:device:hub2:2` (a Hub 2 waiting for setup)

`LOCATION` is the base address of the API.

## Local API

All calls carry `Authorization: Bearer <token>`.

| Goal | Request |
|---|---|
| Hub information | `GET /hubs/me` |
| All devices | `GET /devices` |
| Live changes | `GET /updates` (server-sent events) |
| Set a light | `PUT /light_bulbs/{id}` |
| Set a switch | `PUT /binary_switches/{id}` |
| Set several | `PUT /hub_group` |

A write looks like `{"desired_state":{"powered":true},"nonce":"<random text>"}`.
Brightness goes from 0 to 1. By default only lights and switches work locally.

## Setup

Hub 2 shows up on Bluetooth as `WinkHub2`. The spec lists its three services and
what each value means. The first hub opens a `WINKHUB` Wi-Fi network instead.
Both send your Wi-Fi password as plain text, and both end with the claim code.

## How sure are we?

- **Fairly sure:** search targets, paths and bodies. The vendor app and the python-wink library agree. Nobody checked them on a hub for this spec.
- **Fairly sure:** the Hub 2 Bluetooth services. They were read from the app only.
- **Fuzzy:** port 8888 (from the library only) and which search target belongs to which model.
- **Not known:** how long a token lasts. The app has a message that says the hub must go online from time to time, so it probably stops at some point.

## References

- [python-wink](https://github.com/python-wink/python-wink)
- [Wink Hub quick start](https://www.wink.com/downloads/help/wink-hub/quick-start-guide.pdf)
- [Wink Hub 2 setup guide](https://www.wink.com/downloads/help/wink-hub-2/setup-guide.pdf)
