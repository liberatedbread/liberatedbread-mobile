# Neo Smart Controller C-BR300

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: Neo Smart Blinds
> **Manufacturer Status**: Active

## Overview

A small Wi-Fi bridge that sends 433.92 MHz commands to blind motors from many brands. It has a local web port. The app sends the same local request when the phone is at home. The motors do not report back, so the controller cannot tell where a blind is.

## Hardware

| Property | Value |
|----------|-------|
| Model | C-BR300 |
| Radio | 2.4 GHz Wi-Fi, 433.92 MHz transmitter |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Neo Smart Blinds app, Setup network |
| Confidence | low |

To start setup, hold the S button for 3 seconds. The light flashes blue while it waits for setup, green while it joins the Wi-Fi, and pulses cyan and green when online.

**Factory reset**: no way to clear it was found. One press of the R button only restarts it.

## Pairing

The request carries the controller ID and a blind code. There is no login. Anyone on the network who knows them can move the blinds.

## Protocol Summary

```
GET http://192.168.1.50:8838/neo/v1/transmit?id=<controller id>&command=021.230-01-up!bf&hash=1234567
```

`021.230` is the room code, `01` the channel, `up` the command and `bf` the motor code. All come from the app.

The full machine-readable spec is `device-specs/devices/neo-smart-blinds-controller.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- Port 8838, the path and the three query fields.
- The command words for open, close, stop and favourite.

**Maybes**:

- The TCP variant on port 8839. Only community notes mention it.
- Whether `*l` at the end matters. The app adds it, community clients do not.
- That `!motor` is accepted or needed on every firmware.

**Not known**:

- The body of the answer.
- The direction of the position percentage.
- Whether the controller answers on the network under a name.

## References

- [Smart Controller spec sheet (PDF)](https://neosmartblinds.com/files/NeoSmartBlinds_Smart_Controller_Spec_Sheet_01_2024_EN.pdf)
- [Smart Controller quick manual (PDF)](https://neosmartblinds.com/files/Smart_Controller_CBR300_EN_FR.pdf)
- [Home_Assistant_NeoSmartBlinds](https://github.com/mtgeekman/Home_Assistant_NeoSmartBlinds)
