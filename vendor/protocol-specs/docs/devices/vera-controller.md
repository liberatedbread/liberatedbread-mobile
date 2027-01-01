# Vera home controllers

> **Status**: Identify-only (untested)
> **Protocol**: LAN (HTTP)
> **Manufacturer**: Vera Control (Ezlo Innovation)
> **Manufacturer Status**: Unsupported

## Overview

Home controllers with a plain web interface on the local network.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Confidence | medium (not tried here) |

Connect it with a cable and look up its address in the router.

**Factory reset** (from the support page, not tried here): press the reset button 6 times within
6 seconds on VeraPlus and VeraSecure, or hold it for more than 20 seconds on VeraEdge. The dashboard
has it too, under Settings, Backup. To clear only the network settings, press 3 times within
6 seconds, or hold for 5 to 10 seconds on VeraEdge.

## Pairing

None. Anyone on the network can control the house, so never open the port to the internet.

## Protocol Summary

`http://<address>:3480/data_request?id=sdata` lists devices and scenes with their numbers.

`…?id=lu_action&DeviceNum=5&serviceId=urn:upnp-org:serviceId:SwitchPower1&action=SetTarget&newTargetValue=1`
turns device 5 on.

## How sure are we?

- **Good:** All requests. The maker described them and Home Assistant uses them.
- **Maybe:** Very old firmware may answer a little differently.
- **Not known:** How to find a controller without its address.

See `device-specs/devices/vera-controller.yaml` for the full spec.
