# Harvia Xenio WiFi Sauna Control

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi setup over HTTP, then cloud
> **Manufacturer**: Harvia

## Overview

A control panel for sauna heaters. Setup is local. Heating needs the Harvia
cloud.

## Initial Setup

Start the Wi-Fi setup on the panel. Join its Wi-Fi, `HarviaXenio` and the first
code. The password is `pilvisauna` and the second code.

**Factory reset**: not recorded.

## Protocol Summary

Messages go to `http://192.168.4.1/custom-config` by POST. They are small Protocol
Buffers messages with a command name such as `getDevType`. Other commands set the
Wi-Fi and the MQTT server.

## How sure are we?

- **Read in the app's code**: the address, the message form and all command names.
- **Maybe**: that the panel can be pointed at a local MQTT server.
- **Unknown**: the MQTT messages that start the heater.

## References

- [Harvia Xenio WiFi manual](https://www.manualslib.com/manual/2091160/Harvia-Xenio-Wifi.html)
- [ha-harvia-xenio-wifi](https://github.com/WiesiDeluxe/ha-harvia-sauna)
- [HarviaWiFi](https://github.com/SwiCago/HarviaWiFi)

See `device-specs/devices/harvia-xenio-wifi.yaml` for the full spec.
