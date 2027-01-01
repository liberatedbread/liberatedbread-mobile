# Kuri Home Robot

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy for setup, then WiFi
> **Manufacturer**: Mayfield Robotics (Bosch)
> **Manufacturer Status**: Shut down

## Overview

A small home robot on wheels from 2018. Mayfield closed the same year. Its last software lets
the robot work without a cloud: set up Wi-Fi over Bluetooth, then control it over the home
network.

Machine-readable spec: `device-specs/devices/mayfield-kuri.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Wi-Fi details over Bluetooth |
| Confidence | medium |

1. Switch Kuri on and wait for the chime.
2. Connect and send `get_version`, then `wifi_list`.
3. If the robot was set up before, press its power button once.
4. Send `wifi_connect`, then `wifi_status` every 3 seconds until there is an address.

The password goes over the air in plain text. The app's encryption needed the cloud.

**Factory reset**: Mayfield had a help page for it. We have no copy.

**Rebinding to a new network**: press the power button once and send the new details.

## Pairing

None.

## Protocol

### Bluetooth

The messages are JSON, cut into packets of at most 20 bytes. Each packet ends with a CRC and
must be acknowledged with `00 e1 f0`. Mayfield's document does not mention the packets, so a
client made from it alone does not work. The spec has the layout, the error codes and a
worked `get_version`.

### Home network

| Port | Use |
|------|-----|
| 9000 | WebSocket that starts a WebRTC session |
| 80 | Recorded videos and pictures |
| 22 | SSH, only on the last software |

Camera, sound and control go over WebRTC. Control is rosbridge, so it uses ROS topics. The
spec lists them.

Anyone on the home network can steer the robot and see its camera. Mayfield's security guide
says how to close the ports.

## How sure are we?

**Well supported**: the messages are in Mayfield's document and in its app. The session on
the home network is in the app and in Mayfield's example.

**Maybe**:

- The packet layout comes from the app only.
- The advertised name is probably `kuri-0000` and the end of the serial number.
- A robot without the last software probably cannot be used any more.

We have not tried a robot.

## References

- [Using the BTLE interface](http://docs.freekuri.com/reference/btle/using-the-btle-interface.html)
- [Kuri documentation](https://github.com/KuriRobot/Kuri-Documentation)
