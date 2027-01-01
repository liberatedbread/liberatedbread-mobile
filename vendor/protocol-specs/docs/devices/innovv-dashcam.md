# INNOVV Motorcycle Dashcams

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi HTTP, RTSP
> **Manufacturer**: INNOVV

## Overview

Motorcycle dashcams with their own Wi-Fi. A client can list recordings and show
live video.

## Initial Setup

Park the bike, turn the camera on and join its `INNOVV_` Wi-Fi.

**Factory reset** (K7, from its manual, not tried here): hold the function button on the remote for
10 seconds. Then join the camera's Wi-Fi again with the default password.

## Protocol Summary

One kind is a Novatek camera: `http://192.168.1.254/?custom=1&cmd=3015` lists the
files. The other kind answers at
`http://192.168.10.1:8082/api/getdeviceinfo/?custom=1&cmd=2001` and streams on
port 8554.

## How sure are we?

- **Read in the app's code**: addresses, command numbers and video addresses.
- **From the manual**: the Wi-Fi name of the K7.
- **Maybe**: what the two channels of the second kind show.
- **Unknown**: which model is of which kind.

## References

- [INNOVV K7](https://innovv.com/products/innovv-k7-dashcam)
- [INNOVV K7 manual](https://cdn.shopify.com/s/files/1/0636/9656/8528/files/K7_User_Manual.pdf?v=1791884978)

See `device-specs/devices/innovv-dashcam.yaml` for the full spec.
