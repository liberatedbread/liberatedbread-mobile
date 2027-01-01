# HPE Networking Instant On

> **Status**: Spec Available (untested)
> **Protocol**: BLE name, LAN HTTP
> **Manufacturer**: HPE (Aruba)

## Overview

Small business access points and switches. They are managed in the cloud. A
client can recognise one over Bluetooth, see why it is offline and read a health
page.

## Initial Setup

Set the device up in the HPE Instant On app.

**Factory reset** (AP22): hold the reset button on the bottom with a paper clip for more than 10 seconds.

## Protocol Summary

The Bluetooth name is a base-85 code for the MAC address, the state and the run
time. The spec has the alphabet and an example. The health page is
`http://<address>:8080/swarm.cgi?opcode=smb_debug_info`.

## How sure are we?

- **Read in the app's code**: how the name is decoded and what the states mean.
- **From an open project**: the health page.
- **Unknown**: which models send the name.

## References

- [HPE Instant On access points](https://www.arubainstanton.com/products/access-points/)
- [avivsinai/instantctl](https://github.com/avivsinai/instantctl)

See `device-specs/devices/hpe-instant-on.yaml` for the full spec.
