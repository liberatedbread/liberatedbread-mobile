# Hubitat Elevation Hub

> **Status**: Spec Available (untested)
> **Protocol**: LAN HTTP
> **Manufacturer**: Hubitat

## Overview

A smart home hub with a documented local API. A client can list, read and switch
the devices that the owner shares.

## Initial Setup

On the hub's web page, add the built-in app **Maker API**. Pick the devices and
copy the app number and the access token.

**Factory reset**: not recorded.

## Protocol Summary

`http://<hub>/apps/api/<app>/devices?access_token=<token>` lists the devices.
`/devices/<id>/on` turns one on. `/devices/<id>/setLevel/50` sets a level.

The hub answers an SSDP search for `urn:Hubitat:device:Hub:1`.

## How sure are we?

- **From Hubitat's documents**: the whole Maker API.
- **Read in the app's code**: the SSDP search and the event socket.
- **Unknown**: what the event socket messages look like.

## References

- [Hubitat Maker API](https://docs2.hubitat.com/en/apps/maker-api)
- [Hubitat developer documents](https://docs2.hubitat.com/en/developer)
- [jason0x43/hacs-hubitat](https://github.com/jason0x43/hacs-hubitat)
- [jason0x43/hubitatmaker](https://github.com/jason0x43/hubitatmaker)

See `device-specs/devices/hubitat-hub.yaml` for the full spec.
