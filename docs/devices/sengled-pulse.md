# Sengled Pulse speaker bulb

> **Status**: Identify-only (untested)
> **Protocol**: Classic Bluetooth (A2DP/AVRCP audio)
> **Manufacturer**: Sengled
> **Manufacturer Status**: Unsupported

## Overview

An LED bulb (model `C01-BR30`) with a built-in JBL speaker. Audio is classic Bluetooth; a master
bulb links to satellite bulbs over a 5 GHz radio link. The app's lighting-control frames are
undocumented and were not recovered, so only the audio/identify side is specified.

Machine-readable spec: `device-specs/devices/sengled-pulse.yaml`.

## Identifying it

The master bulb advertises a classic-Bluetooth name beginning `C01-BR30`. It presents A2DP (sink),
AVRCP (target) and an SPP channel.

## Initial Setup

Pair the phone with the Master bulb, named `C01-BR30`. The Satellites join it by themselves. Use the
Pulse app for light and sound.

## How sure are we?

**Reported**: the classic-Bluetooth name and profiles, from product documentation.

**Fuzzy / maybe**: the lighting (brightness) control channel is unknown. As an A2DP/AVRCP device
it will not appear to a CoreBluetooth (BLE GATT) client — pair it as an OS audio device instead.
