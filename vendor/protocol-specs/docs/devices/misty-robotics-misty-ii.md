# Misty II Robot

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Misty Robotics
> **Manufacturer Status**: Active

## Overview

A programmable robot with a screen, camera, arms and wheels. Its local web API is documented by the maker and has no password.

!!! warning "Safety"
    The robot drives by itself and can fall off a table. Put it on the floor with clear space before any drive command. Anyone on the network can send one.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

The Misty app sends the Wi-Fi details over Bluetooth. Two Bluetooth UUIDs are in the app, but what each does is unknown.

1. Use the Misty app to put the robot on Wi-Fi.

## Pairing

None.

## Protocol Summary

JSON over `http://<robot>/api/...`. Live events come from `ws://<robot>/pubsub`. There is no password.

| Command | Sent | What it does |
|---|---|---|
| `get_battery` | `GET /api/battery` | Battery state. |
| `stop_driving` | `POST /api/drive/stop` | Stop the wheels. |
| `halt` | `POST /api/halt` | Stop all motors. |
| `set_led` | `POST /api/led {"Red":{red},"Green":{green},"Blue":{blue}}` | Chest light colour. |
| `led_off` | `POST /api/led {"Red":0,"Green":0,"Blue":0}` | Chest light off. |
| `led_white` | `POST /api/led {"Red":255,"Green":255,"Blue":255}` | Chest light white. |
| `speak` | `POST /api/tts/speak {"Text":"{text}"}` | Say a text. |
| `drive_slowly` | `POST /api/drive/time {"LinearVelocity":10,"AngularVelocity":0,"TimeMs":1000}` | Drive forward slowly for one second. **Advanced.** |

## How sure are we?

Very sure of the web API, which the maker documents. The Bluetooth setup is not understood.

Not known yet:

- The Bluetooth setup messages.
- Whether port 80 is right for the event socket on every version.

See `device-specs/devices/misty-robotics-misty-ii.yaml` for the full spec.
