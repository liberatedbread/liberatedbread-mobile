# Ecovacs Deebot setup

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Ecovacs
> **Manufacturer Status**: Active

## Overview

A Deebot opens its own Wi-Fi network for setup. Your client sends the home Wi-Fi details to it in one HTTP message. Newer robots use Bluetooth for this, and those messages are not known.

Daily control goes through the cloud, or through an open server on your own network.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi; newer models also Bluetooth LE |
| Setup port | 8888. The fixed address is in the spec, as gateway_ip |
| Port | 8888 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | plaintext on older models, encrypted on some newer ones |
| Confidence | low |

Older robots used port 9876 at the same address. The phone may leave the robot network because it has no internet.

**Over the robot's own Wi-Fi**

1. Press the setup button of the robot until it says that it is ready.
2. Join the Wi-Fi network that starts with ECOVACS_.
3. Send set_wifi. Expect: ret is ok.
4. Rejoin the home network and wait for the robot to appear in the vendor app or on your own server.

**Over Bluetooth**

1. Use the vendor app. The messages are not known.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The setup message carries an account number. It is not known if the robot works without one.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Setup `0000ff00-0000-1000-8000-00805f9b34fb` | `0000ff01-0000-1000-8000-00805f9b34fb` | notify | From the robot |
| Setup `0000ff00-0000-1000-8000-00805f9b34fb` | `0000ff02-0000-1000-8000-00805f9b34fb` | write | To the robot |
| Setup `0000ff00-0000-1000-8000-00805f9b34fb` | `0000ff03-0000-1000-8000-00805f9b34fb` | notify | Flow control |
| Setup `0000ff00-0000-1000-8000-00805f9b34fb` | `0000ff04-0000-1000-8000-00805f9b34fb` | notify | From the robot, other |
| Voice module update `0000ffd0-0000-1000-8000-00805f9b34fb` | `0000ffd1-0000-1000-8000-00805f9b34fb` | notify | From the module |
| Voice module update `0000ffd0-0000-1000-8000-00805f9b34fb` | `0000ffd2-0000-1000-8000-00805f9b34fb` | write | To the module |
| Voice module update `0000ffd0-0000-1000-8000-00805f9b34fb` | `0000ffd3-0000-1000-8000-00805f9b34fb` | write | Other |

| Method | Path | What it does |
|---|---|---|
| POST | `/req.do` | The same, used by newer models. |
| POST | `/rcp.do` | JSON. td is the kind of message. Port 8888 on the fixed address in the spec, in the network of the robot. |

| Request | Body |
|---|---|
| Give the robot the Wi-Fi details. | `{"td":"SetApConfig","s":"{ssid}","p":"{password}","u":"{user_id}","sc":"{code}","sck2":"{key}"}` |
| Ask the robot how the setup is going (`/req.do`). | `{"td":"GetWCInfo"}` |

The app checks the result with the vendor cloud, not with the robot.

Some newer models want the values encrypted. They say so in their answer to a UDP broadcast on port
31010. The spec tells how the key is made.

See `device-specs/devices/ecovacs-deebot-setup.yaml` for every field.

## How sure are we?

Well supported:

- The address, the port and the keys of the setup message.

Maybes:

- Which models want encryption.
- If a made-up account number works.
- If the robot can be pointed to your own server during setup.

Still unknown:

- The Bluetooth messages.
- If lb can point the robot to another server. That would be very useful.
- Which models use which way.

## References

- [MVladislav/bumper](https://github.com/MVladislav/bumper)
- [DeebotUniverse/client.py](https://github.com/DeebotUniverse/client.py)
